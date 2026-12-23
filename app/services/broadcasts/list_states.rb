module Broadcasts
  class ListStates
    def self.for(broadcasts, workspace_id)
      # A started dispatch is final. Otherwise show the latest review, even
      # when an earlier request for the same broadcast was scheduled.
      selected = BroadcastApproval.where(broadcast_id: broadcasts.map(&:id)).group(:broadcast_id)
        .select("COALESCE(MAX(id) FILTER (WHERE schedule_state = 'sending'), MAX(id))")

      # Match BroadcastApproval#delivery_rows. A previous suppression still
      # counts if that contact is on this snapshot. Walk each snapshot once
      # and use the unique broadcast/contact/channel index for each result.
      rows = BroadcastApproval.where(id: selected).joins(:broadcast).group(:id).joins(<<~SQL)
        LEFT JOIN json_each(CASE WHEN broadcast_approvals.schedule_state = 'sending'
          THEN broadcast_approvals.snapshot END) AS reader ON TRUE
        LEFT JOIN deliveries AS result ON result.broadcast_id = broadcast_approvals.broadcast_id
          AND result.contact_id = json_extract(reader.value, '$[0]')
          AND result.channel_type = 'email' AND result.workspace_id = broadcasts.workspace_id
          AND result.broadcast_approval_id <= broadcast_approvals.id
      SQL
      approvals = rows.select(:id, :broadcast_id, :status, :schedule_state, :submitted_by_id, :decided_by_id, :decided_at,
        "json_type(broadcast_approvals.intent, '$.marketing') AS profile_type",
        "GROUP_CONCAT(DISTINCT result.status) AS outcomes").to_a
      warnings = BroadcastApproval.review_warnings(approvals, workspace_id)
      approvals.to_h do |approval|
        [ approval.broadcast_id, labels(approval, warnings.include?(approval.id)) ]
      end
    end

    def self.labels(approval, blocked)
      decision = approval.status
      schedule = approval.schedule_state
      marketing = approval.profile_type == "object"
      results = approval.outcomes.to_s.split(",")
      return [ "reviews.pending" ] if decision == "pending"
      return [ "flow.#{decision}" ] unless schedule || blocked

      labels = decision == "approved" ? [] : [ "flow.#{decision}" ]
      if blocked
        labels << "review_policy.missing"
        return labels unless schedule
        return labels << "reviews.inactive_schedule" if schedule == "scheduled"
      end
      if schedule == "scheduled"
        return labels << "reviews.inactive_schedule" unless decision == "approved"

        labels << "broadcast.states.scheduled"
        labels << "guide.paused" if marketing && Broadcasts.dispatch_paused?
      end
      return labels << "approval.local" unless marketing
      return labels if schedule == "scheduled"

      state = Broadcast.marketing_submission_status(decision, results, blocked:)
      labels << (state == "sending" && Broadcasts.dispatch_paused? ? "guide.paused" : "broadcast.states.#{state}")
      labels << "broadcast.states.awaiting_confirmation" if state == "sending" && results.include?("unknown")
      labels
    end
    private_class_method :labels
  end
end
