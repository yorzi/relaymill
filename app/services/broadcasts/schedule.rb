module Broadcasts
  class Schedule
    def initialize(approval)
      @approval = approval
      @broadcast = approval.broadcast
    end

    def register!(user)
      @broadcast.with_lock do
        unless @broadcast.workspace.memberships.exists?(user: user, role: %w[admin editor])
          raise BroadcastApproval::Forbidden
        end
        return :conflict unless @broadcast.scheduled_at
        checks = @approval.check_frozen_recipients!
        return :conflict unless checks
        return :ok if @approval.schedule_state
        # Web confirmation must cover the same eligibility decisions used by
        # this registration. Releasing the lock to check the form would let
        # a later opt-out or renewed permission change the approved count.
        return :review if block_given? && !yield(checks)

        write_deliveries(checks.reject { |row| row[:status] == :permission_recorded })
        @approval.update!(schedule_state: "scheduled", scheduled_by_id: user.id)
        :ok
      end
    end

    def start_if_due!(now)
      return if Broadcasts.dispatch_paused?

      @broadcast.with_lock do
        return unless @broadcast.scheduled_at && @broadcast.scheduled_at <= now
        return unless @approval.reload.schedule_state == "scheduled"
        checks = @approval.check_frozen_recipients!
        return unless checks
        # A hold may start while checking the audience. Leave the schedule
        # pending so the next scan checks permission again before claiming.
        return if Broadcasts.dispatch_paused?

        changed = BroadcastApproval.due(now).where(id: @approval.id)
          .update_all(schedule_state: "sending", updated_at: now)
        if changed == 1
          write_deliveries(checks)
          # Earlier suppressions can leave even eligible readers without a new
          # claim. Let the listener check committed rows, just as on an update.
          if @approval.intent.key?("marketing")
            ActiveRecord.after_all_transactions_commit { RelayMill::Reviews.processed(@broadcast.id, @approval.id) }
          end
        end
      end
    end

    private

    def write_deliveries(checks)
      rows = checks.map do |row|
        eligible = row[:status] == :permission_recorded
        { workspace_id: @broadcast.workspace_id, broadcast_id: @broadcast.id, broadcast_approval_id: @approval.id,
          channel_account_id: @broadcast.channel_account_id, channel_type: @broadcast.channel_type,
          contact_id: row[:contact_id], channel_identity_id: row[:identity_id], address_version: row[:version],
          marketing: @approval.intent.key?("marketing"),
          status: eligible ? "claiming" : "suppressed", suppression_reason: eligible ? nil : row[:status].to_s }
      end
      Delivery.insert_all(rows, unique_by: %i[broadcast_id contact_id channel_type]) unless rows.empty?
    end
  end
end
