module Broadcasts
  class ListStates
    def self.for(broadcasts)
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
      rows.pluck(:broadcast_id, :status, :schedule_state, Arel.sql("json_type(broadcast_approvals.intent, '$.marketing')"),
        Arel.sql("GROUP_CONCAT(DISTINCT result.status)")).to_h do |id, decision, schedule, profile, results|
        [ id, labels(decision, schedule, profile == "object", results.to_s.split(",")) ]
      end
    end

    def self.labels(decision, schedule, marketing, results)
      return [ "reviews.pending" ] if decision == "pending"
      return [ "flow.#{decision}" ] unless schedule

      labels = decision == "approved" ? [] : [ "flow.#{decision}" ]
      if schedule == "scheduled"
        return labels << "reviews.inactive_schedule" unless decision == "approved"

        labels << "broadcast.states.scheduled"
        labels << "guide.paused" if marketing && Broadcasts.dispatch_paused?
      end
      return labels << "approval.local" unless marketing
      return labels if schedule == "scheduled"

      state = Broadcast.marketing_submission_status(decision, results)
      labels << (state == "sending" && Broadcasts.dispatch_paused? ? "guide.paused" : "broadcast.states.#{state}")
      labels << "broadcast.states.awaiting_confirmation" if state == "sending" && results.include?("unknown")
      labels
    end
    private_class_method :labels
  end
end
