class SubmitMarketingDeliveriesJob < ApplicationJob
  # A tick carries no individual delivery. Pending rows stay in the primary
  # database until a scan claims them, including after a pause or restart.
  limits_concurrency to: 1, key: "scan", on_conflict: :discard

  def perform
    return if Broadcasts.dispatch_paused? || !owns_scan?

    # A steady stream of new broadcasts must not keep this tick alive.
    # Bound the ID range only. Each page and claim still checks live state.
    last_id = Delivery.uncached { Delivery.maximum(:id) } || 0
    audience_cache = Broadcasts::Intent::AudienceDigests.new
    Delivery.ready_for_submission.find_each(batch_size: 50, finish: last_id) do |delivery|
      Broadcasts::SubmitDelivery.call(delivery, audience_cache: audience_cache)
      # Stop before the enumerator can fetch another page. The claim still
      # checks the pause independently before starting an attempt.
      break if Broadcasts.dispatch_paused?
    end
  end

  private

  def owns_scan?
    # Inline callers have no queue claim. The per-delivery lock and durable
    # attempt check remain authoritative for them and for interrupted workers.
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
