# frozen_string_literal: true

class McpEndpoint
  # The SDK filters available tools per request. Recheck the same choices
  # against the current token and membership under the broadcast lock.
  class BroadcastAction < MCP::Tool
    def self.with_broadcast(server_context, workspace_id, broadcast_id, action, scope: "mcp:write")
      credential = server_context.auth_info
      token = credential.access(scope, workspace_id)
      return failure("unavailable") if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

      return failure("action_not_granted") unless token.broadcast_allowed?(action)

      broadcast = token.membership.workspace.broadcasts.find(broadcast_id)
      broadcast.with_lock do
        current = McpToken.uncached { credential.access(scope, workspace_id) }
        unless current.id == token.id && current.broadcast_allowed?(action)
          next failure("action_not_granted")
        end

        yield broadcast, current
      end
    rescue DraftProposal::Unavailable, ActiveRecord::RecordNotFound, BroadcastApproval::Forbidden
      failure("unavailable")
    end

    def self.review_digest(item, token)
      latest = item.broadcast.broadcast_approvals.maximum(:id)
      Broadcasts::Intent.digest([ token.id.to_s, item.intent_digest, item.sender, latest.to_s ])
    end

    def self.failure(code)
      response({ code: code }, error: true)
    end

    def self.response(payload, error: false)
      MCP::Tool::Response.new([ { type: "text", text: JSON.generate(payload) } ], structured_content: payload, error: error)
    end
    private_class_method :with_broadcast, :review_digest, :failure, :response
  end
end
