# frozen_string_literal: true

class McpEndpoint
  class RequestBroadcastApproval < BroadcastAction
    class Changed < StandardError; end

    tool_name "request_broadcast_approval"
    description "Submit the reviewed version of a saved email for human approval. This never approves or schedules it."
    annotations(read_only_hint: false, destructive_hint: true, open_world_hint: true)
    input_schema(type: "object", properties: {
      workspace_id: { type: "integer", minimum: 1 }, broadcast_id: { type: "integer", minimum: 1 },
      review_digest: { type: "string", pattern: "^[0-9a-f]{64}$" }, confirm_all_contacts: { type: "boolean" }
    }, required: %w[workspace_id broadcast_id review_digest], additionalProperties: false)

    def self.call(workspace_id:, broadcast_id:, review_digest:, server_context:, confirm_all_contacts: false)
      with_broadcast(server_context, workspace_id, broadcast_id, :submit) do |broadcast, token|
        if broadcast.segment_id.nil? && !confirm_all_contacts.equal?(true)
          next failure("confirmation_required")
        end
        next failure("review_active") if broadcast.broadcast_approvals.current.exists?

        approval = BroadcastApproval.submit!(broadcast, token.membership.user) do |item|
          raise Changed unless review_digest(item, token) == review_digest
        end
        response({ approval_id: approval.id, state: approval.status })
      end
    rescue Changed
      failure("review_changed")
    rescue BroadcastApproval::InvalidSubmission, Broadcast::InvalidRecipient
      failure("review_unavailable")
    end
  end
end
