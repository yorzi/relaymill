# frozen_string_literal: true

class McpEndpoint
  # The SDK filters available tools per request. Recheck the same choices
  # against the current token and membership under the broadcast lock.
  class BroadcastAction < MCP::Tool
    def self.with_broadcast(server_context, workspace_id, broadcast_id, action, scope: "mcp:write", confirm_all_contacts: false)
      credential = server_context.auth_info
      token = credential.access(scope, workspace_id)
      return failure("unavailable") if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

      return failure("action_not_granted") unless token.broadcast_allowed?(action)

      broadcast = token.membership.workspace.broadcasts.find(broadcast_id)
      needs_confirmation = action == :submit && scope == "mcp:write" && !confirm_all_contacts.equal?(true)
      if action == :submit
        if needs_confirmation && broadcast.segment_id.nil?
          return failure("confirmation_required")
        end
        return failure("review_active") if broadcast.broadcast_approvals.current.exists?
      end

      # Both paths yield under the broadcast lock. Only review renders a
      # candidate first, without reserving the writer during that work.
      checked = lambda do |item = nil|
        current = McpToken.uncached { credential.access(scope, workspace_id) }
        next failure("unavailable") if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"
        unless current.id == token.id && current.broadcast_allowed?(action)
          next failure("action_not_granted")
        end
        next failure("confirmation_required") if needs_confirmation && broadcast.segment_id.nil?
        next failure("review_active") if item && broadcast.broadcast_approvals.current.exists?

        yield broadcast, current, item
      end
      if action == :submit
        BroadcastApproval.with_review(broadcast, token.membership.user, &checked)
      else
        broadcast.with_lock { checked.call }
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
