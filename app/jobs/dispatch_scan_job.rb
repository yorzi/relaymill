# Scan ticks have no individual payload. Each kind has its own slot, and
# due work stays in the primary database for the next tick after a pause.
class DispatchScanJob < ApplicationJob
  limits_concurrency to: 1, key: "scan", on_conflict: :discard

  def perform
    return if Broadcasts.dispatch_paused? || !owns_scan?

    scan
  end

  private

  def owns_scan?
    # Inline callers have no queue claim. Individual claims and durable
    # attempts still protect each item, including after an interruption.
    return true unless provider_job_id && queue_adapter.is_a?(ActiveJob::QueueAdapters::SolidQueueAdapter)

    # A long run can outlive its semaphore. Older jobs have no semaphore at
    # all. SQLite serializes claim insertion, so use claim order, not enqueue
    # order: a late claim of an older job must not preempt a running scan.
    SolidQueue::ClaimedExecution.uncached do
      scans = SolidQueue::ClaimedExecution.joins(:job).merge(SolidQueue::Job.where(class_name: self.class.name, finished_at: nil))
      scans.order(:id).pick(:job_id) == provider_job_id
    end
  end
end
