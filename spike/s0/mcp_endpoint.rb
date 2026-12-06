# frozen_string_literal: true

require "mcp"

module S0
  class ToolCredential < MCP::Server::OAuth::AccessToken
    attr_reader :missing_scope

    def self.verify(raw)
      principal = Identity.resolve(raw)
      return unless principal

      new(token: raw, subject: principal.user_id.to_s, scopes: principal.scopes,
          resource: RESOURCE, claims: {workspace_id: principal.workspace_id})
    end

    def workspaces_for(scope)
      unless scope?(scope)
        @missing_scope = scope
        raise MCP::Server::OAuth::InsufficientScopeError.new(required_scopes: [scope])
      end

      Workspace.where(id: claims.fetch(:workspace_id))
    end
  end

  class WorkspaceProbe < MCP::Tool
    tool_name "workspace_probe"
    description "Read a synthetic workspace's name."
    annotations(read_only_hint: true, destructive_hint: false, open_world_hint: false)
    input_schema(type: "object", properties: {workspace_id: {type: "integer"}},
                 required: ["workspace_id"], additionalProperties: false)

    def self.call(workspace_id:, server_context:)
      name = server_context.auth_info.workspaces_for("mcp:read").where(id: workspace_id).pick(:name)
      MCP::Tool::Response.new([{type: "text", text: name || "Workspace unavailable"}], error: name.nil?)
    end
  end

  class WorkspaceRenameProbe < MCP::Tool
    tool_name "workspace_rename_probe"
    description "Rename a synthetic workspace."
    annotations(destructive_hint: true, idempotent_hint: true, open_world_hint: false)
    input_schema(type: "object",
                 properties: {workspace_id: {type: "integer"}, name: {type: "string", minLength: 1, maxLength: 80}},
                 required: ["workspace_id", "name"], additionalProperties: false)

    def self.call(workspace_id:, name:, server_context:)
      # The update itself includes both the verified and requested workspace IDs.
      changed = server_context.auth_info.workspaces_for("mcp:write").where(id: workspace_id).update_all(name: name)
      MCP::Tool::Response.new([{type: "text", text: changed == 1 ? name : "Workspace unavailable"}], error: changed != 1)
    end
  end

  class McpEndpoint
    RESOURCE_METADATA = MCP::Server::OAuth::ProtectedResourceMetadata.new(
      resource: RESOURCE, authorization_servers: [ORIGIN], scopes_supported: SCOPES
    )
    NOT_FOUND = ->(_env) { [404, {}, []] }
    METADATA_ENDPOINT = MCP::Server::OAuth::ProtectedResourceMetadataMiddleware.new(NOT_FOUND, RESOURCE_METADATA)

    SERVER = MCP::Server.new(name: "relaymill-s0", tools: [WorkspaceProbe, WorkspaceRenameProbe])
    TRANSPORT = MCP::Server::Transports::StreamableHTTPTransport.new(
      SERVER, stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
      token_verifier: ToolCredential, resource_metadata: RESOURCE_METADATA
    )
    SERVER.transport = TRANSPORT

    def self.metadata
      METADATA_ENDPOINT
    end

    def self.call(env)
      return NOT_FOUND.call(env) unless env["PATH_INFO"] == "/mcp"

      response = TRANSPORT.call(env)
      # The SDK maps a tool-level scope refusal to JSON-RPC. Publish the HTTP
      # step-up challenge required by clients, using only this request's verdict.
      missing = env[MCP::Server::OAuth::ENV_KEY]&.missing_scope
      return response unless missing

      response.last.close if response.last.respond_to?(:close)
      MCP::Server::OAuth::Challenge.insufficient_scope_response(scope: missing,
        resource_metadata: RESOURCE_METADATA.well_known_url)
    end
  end
end
