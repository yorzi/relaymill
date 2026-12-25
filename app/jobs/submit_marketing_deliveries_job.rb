class SubmitMarketingDeliveriesJob < DispatchScanJob
  private

  def scan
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
end
