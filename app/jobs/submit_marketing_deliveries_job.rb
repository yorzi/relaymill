class SubmitMarketingDeliveriesJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    Delivery.ready_for_submission.find_each(batch_size: 50) do |delivery|
      Broadcasts::SubmitDelivery.call(delivery)
      # Stop before the enumerator can fetch another page. The claim still
      # checks the pause independently before starting an attempt.
      break if Broadcasts.dispatch_paused?
    end
  end
end
