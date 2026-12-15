class ScanOrderEventsJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    RelayMill::Connectors::Orders.adapters.each(&:enqueue_pending_orders)
  end
end
