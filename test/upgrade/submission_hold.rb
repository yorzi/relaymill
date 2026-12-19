# frozen_string_literal: true

# Loaded only by the isolated schedule probe, with a different process
# for each phase. A transport call must fail even inside the offline image.
module SubmissionHold
  def self.configure(sender)
    adapter = RelayMill::Senders::Registry.fetch(sender.provider)
    raise unless adapter == RelayMill::Senders::AwsSes
    adapter.define_singleton_method(:submit_marketing) { |**| raise "Unexpected submission" }

    Rails.application.config.x.ses_marketing = { "channel_#{sender.id}".to_sym => {
      enabled: true, workspace_id: sender.workspace_id, from_address: sender.from_address, region: sender.region,
      postal_address: "45 River Lane, Bay City", public_origin: "https://studio.example.test",
      channel_revision: sender.updated_at.utc.iso8601(6), dkim_headers_verified: true, postal_address_verified: true,
      topic_arn: "arn:aws:sns:eu-west-1:123456789012:studio", configuration_set: "studio"
    } }
  end

  def self.check(phase, flag)
    raise unless Delivery.where(status: "suppressed", suppression_reason: "unsubscribed").one?
    message = Delivery.where(marketing: true).where.not(status: "suppressed").sole
    raise unless Broadcasts.dispatch_paused?
    SubmitMarketingDeliveriesJob.perform_now
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    raise if Broadcasts.dispatch_paused?

    if phase == "review"
      original = DeliveryAttempt.sole.attributes
      2.times { SubmitMarketingDeliveriesJob.perform_now }
      raise unless DeliveryAttempt.sole.attributes == original
    else
      raise unless message.status == "claiming" && DeliveryAttempt.none?
      pause = -> { ENV[flag] = "1" }
      listener = lambda do |event|
        next unless event.payload[:name] == "DeliveryAttempt Create"
        phase == "commit" ? ActiveRecord.after_all_transactions_commit(&pause) : pause.call
      end
      ActiveSupport::Notifications.subscribed(listener, "sql.active_record") { SubmitMarketingDeliveriesJob.perform_now }
      raise unless Broadcasts.dispatch_paused?
      return if phase == "insert" && message.reload.status == "claiming" && DeliveryAttempt.none?
      raise unless phase == "commit"
    end
    attempt = DeliveryAttempt.sole
    raise unless message.reload.status == "unknown" && !message.retryable? && attempt.delivery_id == message.id &&
      attempt.outcome == "unknown" && !attempt.responded_at
  end
end
