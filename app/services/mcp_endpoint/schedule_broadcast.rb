# frozen_string_literal: true

class McpEndpoint
  # Deliberately absent from HOST. A write scope alone cannot extend a
  # personal draft grant to scheduling. Only the isolated test host provides
  # the additional per-token decision.
  class ScheduleBroadcast < MCP::Tool
    tool_name "schedule_broadcast"
    description "Register the approved email version at its saved time. Without a segment, explicitly confirm the frozen audience."
    annotations(read_only_hint: false, destructive_hint: true, idempotent_hint: true, open_world_hint: true)
    input_schema(type: "object", properties: {
      workspace_id: { type: "integer", minimum: 1 }, broadcast_id: { type: "integer", minimum: 1 },
      approval_id: { type: "integer", minimum: 1 }, confirm_all_contacts: { type: "boolean" }
    }, required: %w[workspace_id broadcast_id], additionalProperties: false)

    def self.call(workspace_id:, broadcast_id:, server_context:, approval_id: nil, confirm_all_contacts: false)
      credential = server_context.auth_info
      token = credential.access("mcp:write", workspace_id)
      return failure("unavailable") if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

      return failure("action_not_granted") unless permitted?(server_context, token)

      broadcast = token.membership.workspace.broadcasts.find(broadcast_id)
      broadcast.with_lock do
        current = McpToken.uncached { credential.access("mcp:write", workspace_id) }
        unless current.id == token.id && permitted?(server_context, current)
          next failure("action_not_granted")
        end
        if broadcast.segment_id.nil? && !confirm_all_contacts.equal?(true)
          next failure("confirmation_required")
        end

        approval = broadcast.broadcast_approvals.find_by(id: approval_id, status: "approved")
        unless approval&.decided_by_id && approval.decided_at && !approval.revoked_at && approval.snapshot.present?
          next failure("approval_required")
        end
        next failure("time_required") unless broadcast.scheduled_at
        next failure("already_started") if approval.schedule_state == "sending"

        # The shared scheduler rechecks the entire intent and every frozen
        # identity under this same lock. It never starts a worker here.
        result = Broadcasts::Schedule.new(approval).register!(current.membership.user)
        next failure("approval_required") unless result == :ok

        response({ approval_id: approval.id, state: "scheduled" })
      end
    rescue DraftProposal::Unavailable, ActiveRecord::RecordNotFound, BroadcastApproval::Forbidden
      failure("unavailable")
    end

    def self.permitted?(context, token)
      token.write_allowed? && context.respond_to?(:broadcast_allowed?) && context.broadcast_allowed?(token, :schedule)
    end

    def self.failure(code)
      response({ code: code }, error: true)
    end

    def self.response(payload, error: false)
      MCP::Tool::Response.new([ { type: "text", text: JSON.generate(payload) } ], structured_content: payload, error: error)
    end
    private_class_method :permitted?, :failure, :response
  end
end
