# frozen_string_literal: true

class McpEndpoint
  class ScheduleBroadcast < BroadcastAction
    tool_name "schedule_broadcast"
    description "Schedule the saved email for its approved future time. Provide the approval_id from the human-approved request. " \
      "If the time has arrived, a person must confirm in the web app. Without a segment, explicitly confirm the frozen audience."
    annotations(read_only_hint: false, destructive_hint: true, idempotent_hint: true, open_world_hint: true)
    input_schema(type: "object", properties: {
      workspace_id: { type: "integer", minimum: 1 }, broadcast_id: { type: "integer", minimum: 1 },
      approval_id: { type: "integer", minimum: 1, description: "Required to schedule. Use the ID of the approved request for this broadcast." },
      confirm_all_contacts: { type: "boolean", description: "Without a segment, check the frozen recipient list and pass true to confirm it." }
    }, required: %w[workspace_id broadcast_id], additionalProperties: false)

    def self.call(workspace_id:, broadcast_id:, server_context:, approval_id: nil, confirm_all_contacts: false)
      with_broadcast(server_context, workspace_id, broadcast_id, :schedule) do |broadcast, current|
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
        result = Broadcasts::Schedule.new(approval).register!(current.membership.user) do
          broadcast.scheduled_at > Time.current
        end
        next failure("human_review_required") if result == :review
        next failure("approval_required") unless result == :ok

        response({ approval_id: approval.id, state: "scheduled" })
      end
    end
  end
end
