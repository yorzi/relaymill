require "mcp"

class McpEndpoint
  class Credential < MCP::Server::OAuth::AccessToken
    attr_reader :missing_scope

    def self.lookup(raw)
      McpToken.authenticate(raw)
    end

    def self.verify(raw)
      record = lookup(raw)
      return unless record

      scopes = []
      scopes << "mcp:read" if record.read_allowed?
      scopes << "mcp:write" if record.write_allowed?
      new(token: raw, scopes: scopes, expires_at: record.expires_at.to_i,
        subject: record.membership.user_id.to_s, claims: { workspace_id: record.membership.workspace_id,
          submit: record.broadcast_allowed?(:submit), schedule: record.broadcast_allowed?(:schedule) })
    end

    def access(scope, workspace_id)
      unless scope?(scope)
        @missing_scope = scope
        raise MCP::Server::OAuth::InsufficientScopeError.new(required_scopes: [ scope ])
      end
      record = self.class.lookup(token)
      unless record && record.membership.workspace_id == workspace_id && record.membership.user_id.to_s == subject
        raise DraftProposal::Unavailable
      end
      record
    end
  end

  class NativeCredential < Credential
    def self.lookup(raw)
      super || McpToken.authenticate_oauth(raw)
    end
  end

  class Summary < MCP::Tool
    tool_name "workspace_summary"
    description "Count contacts, segments and broadcasts in the current workspace. Counts do not imply consent."
    annotations(read_only_hint: true, destructive_hint: false, open_world_hint: false)
    input_schema(type: "object", properties: { workspace_id: { type: "integer" } },
      required: [ "workspace_id" ], additionalProperties: false)

    def self.call(workspace_id:, server_context:)
      workspace = server_context.auth_info.access("mcp:read", workspace_id).membership.workspace
      McpEndpoint.response(contacts: workspace.contacts.count, segments: workspace.segments.count,
        broadcasts: workspace.broadcasts.count)
    rescue DraftProposal::Unavailable, ActiveRecord::RecordNotFound
      McpEndpoint.unavailable
    end
  end

  class Suggest < MCP::Tool
    tool_name "suggest_email_draft"
    description "Submit copy for personal review. Reuse a request ID only for identical copy. No audience, approval or send."
    annotations(read_only_hint: false, destructive_hint: false, idempotent_hint: true, open_world_hint: false)
    input_schema(type: "object", properties: { workspace_id: { type: "integer" },
      request_id: { type: "string", maxLength: 80 }, topic: { type: "string", maxLength: 80 },
      subject: { type: "string", maxLength: 250 }, body_markdown: { type: "string", maxLength: 20_000 } },
      required: %w[workspace_id request_id topic subject body_markdown], additionalProperties: false)

    def self.call(workspace_id:, request_id:, topic:, subject:, body_markdown:, server_context:)
      token = server_context.auth_info.access("mcp:write", workspace_id)
      record = DraftProposal.suggest!(token.membership, token: token, source: "mcp",
        topic: topic, subject: subject, body_markdown: body_markdown, request_id: request_id)
      McpEndpoint.response(proposal_id: record.id)
    rescue DraftProposal::Unavailable, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      McpEndpoint.unavailable
    end
  end

  def self.response(**values)
    MCP::Tool::Response.new([ { type: "text", text: JSON.generate(values) } ])
  end

  def self.unavailable
    MCP::Tool::Response.new([ { type: "text", text: "Workspace or suggestion unavailable" } ], error: true)
  end

  def initialize(server)
    @personal = self.class.transport(server, Credential)
    @native = self.class.transport(server, NativeCredential)
    server.transport = @personal
  end

  def self.transport(server, verifier)
    MCP::Server::Transports::StreamableHTTPTransport.new(server, stateless: true,
      enable_json_response: true, serve_subscriptions_listen: false, token_verifier: verifier,
      allowed_hosts: [ ENV["RELAYMILL_MCP_HOST"].presence ].compact)
  end

  # The SDK uses this list for both discovery and resolution. Keep the
  # original pair for older grants and never modify a shared tool list.
  HOST = new(MCP::Server.new(name: "relaymill", tools: [ Summary, Suggest ]).tap do |server|
    server.tools_list_handler do |_params, server_context:|
      choices = server_context.auth_info.claims
      tools = [ Summary, Suggest ]
      tools.push(PreviewBroadcastApproval, RequestBroadcastApproval) if choices[:submit]
      tools << ScheduleBroadcast if choices[:schedule]
      tools
    end
  end)

  def self.call(env)
    HOST.call(env)
  end

  def call(env)
    issuer = McpOauth.issuer(Rack::Request.new(env))
    metadata = "#{issuer}/.well-known/oauth-protected-resource/mcp" if issuer
    response = (issuer ? @native : @personal).call(env)
    if issuer && response.first == 401
      response.last.close if response.last.respond_to?(:close)
      challenge = MCP::Server::OAuth::Challenge
      return challenge.missing_token_response(resource_metadata: metadata) if env["HTTP_AUTHORIZATION"].blank?

      return challenge.invalid_token_response(resource_metadata: metadata)
    end
    missing = env[MCP::Server::OAuth::ENV_KEY]&.missing_scope
    return response unless missing

    response.last.close if response.last.respond_to?(:close)
    MCP::Server::OAuth::Challenge.insufficient_scope_response(scope: missing, resource_metadata: metadata)
  end
end
