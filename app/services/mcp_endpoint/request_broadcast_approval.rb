# frozen_string_literal: true

class McpEndpoint
  class RequestBroadcastApproval < BroadcastAction
    tool_name "request_broadcast_approval"
    description "Submit the reviewed version of a saved email for human approval. This never approves or schedules it."
    annotations(read_only_hint: false, destructive_hint: true, open_world_hint: true)
    input_schema(type: "object", properties: {
      workspace_id: { type: "integer", minimum: 1 }, broadcast_id: { type: "integer", minimum: 1 },
      review_digest: { type: "string", pattern: "^[0-9a-f]{64}$" }, confirm_all_contacts: { type: "boolean" }
    }, required: %w[workspace_id broadcast_id review_digest], additionalProperties: false)

    def self.call(workspace_id:, broadcast_id:, review_digest:, server_context:, confirm_all_contacts: false)
      with_broadcast(server_context, workspace_id, broadcast_id, :submit, confirm_all_contacts: confirm_all_contacts) do |_, token, item|
        next failure("review_changed") unless review_digest(item, token) == review_digest

        item.save!
        response({ approval_id: item.id, state: item.status })
      end
    rescue BroadcastApproval::ReviewChanged
      failure("review_changed")
    rescue BroadcastApproval::InvalidSubmission, Broadcast::InvalidRecipient
      failure("review_unavailable")
    end
  end
end
