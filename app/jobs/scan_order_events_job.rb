class ScanOrderEventsJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    RelayMill::Connectors::Orders.adapters.each do |adapter|
      break if Broadcasts.dispatch_paused?

      adapter.enqueue_pending_orders
    end
  end
end
