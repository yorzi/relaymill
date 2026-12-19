class DispatchSequenceStepsJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    # A due enrollment is itself the durable intent. Capture the step ID
    # before claiming, so stale jobs cannot submit a newly advanced step.
    due = SequenceEnrollment.where(status: "running", due_at: ..Time.current).where(<<~SQL)
      NOT EXISTS (
        SELECT 1 FROM deliveries
        WHERE deliveries.sequence_enrollment_id = sequence_enrollments.id
          AND deliveries.sequence_step_id = sequence_enrollments.current_step_id
          AND deliveries.status NOT IN ('provider_accepted','delivered')
      )
    SQL
    due.find_each(batch_size: 50) do |entry|
      Sequences::Dispatch.call(entry, step_id: entry.current_step_id)
      break if Broadcasts.dispatch_paused?
    end
  end
end
