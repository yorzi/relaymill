class RefreshSequenceVersionsJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    SequenceVersion.current.find_each do |version|
      break if Broadcasts.dispatch_paused?

      version.sequence.with_lock(requires_new: true) do
        version.reload
        next unless %w[pending approved].include?(version.status)
        if !version.matches?
          version.supersede!
        elsif version.ends_at && version.ends_at <= Time.current
          version.stop_open!("expired")
        elsif version.status == "approved"
          now = Time.current
          version.sequence.roll!(now)
          version.steps.where.not(expires_minutes: nil).each do |step|
            version.enrollments.open_records.where(current_step: step, occurred_at: ..(now - step.expires_minutes.minutes))
              .update_all(status: "stopped", reason: "step_expired", updated_at: now)
          end
        end

        # The period and the expiring entries belong to one refresh. Leave
        # both for a fresh scan if a hold starts while the lock is held.
        raise ActiveRecord::Rollback if Broadcasts.dispatch_paused?
      end
      break if Broadcasts.dispatch_paused?
    end
  end
end
