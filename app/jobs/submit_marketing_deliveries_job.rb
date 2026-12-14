class SubmitMarketingDeliveriesJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    Delivery.ready_for_submission.find_each(batch_size: 50) do |delivery|
      Broadcasts::SubmitDelivery.call(delivery)
    end
  end
end
