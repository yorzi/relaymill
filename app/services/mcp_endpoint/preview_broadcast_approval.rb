# frozen_string_literal: true

class McpEndpoint
  class PreviewBroadcastApproval < BroadcastAction
    tool_name "preview_broadcast_approval"
    description "Count the current eligible list of a saved email draft for review. No contact details or message content."
    annotations(read_only_hint: true, destructive_hint: false, open_world_hint: false)
    input_schema(type: "object", properties: {
      workspace_id: { type: "integer", minimum: 1 }, broadcast_id: { type: "integer", minimum: 1 }
    }, required: %w[workspace_id broadcast_id], additionalProperties: false)

    def self.call(workspace_id:, broadcast_id:, server_context:)
      with_broadcast(server_context, workspace_id, broadcast_id, :submit, scope: "mcp:read") do |broadcast, token|
        next failure("review_active") if broadcast.broadcast_approvals.current.exists?

        item = BroadcastApproval.prepare(broadcast, token.membership.user)
        response({ count: item.snapshot.size, requires_confirmation: broadcast.segment_id.nil?,
          review_digest: review_digest(item, token) })
      end
    rescue BroadcastApproval::InvalidSubmission, Broadcast::InvalidRecipient
      failure("review_unavailable")
    end
  end
end
