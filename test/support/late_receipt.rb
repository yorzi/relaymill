# frozen_string_literal: true

require "action_dispatch/testing/integration"
require_relative "signed_notification"

# The browser signals when it has read each result. Submit the synthetic
# notifications to the existing Rails endpoint without a separate listener.
class LateReceipt < ActionDispatch::Integration::Session
  include SignedNotification

  def initialize(account)
    raise unless Rails.env.test?

    super(Rails.application)
    @account = account
    @settings = Rails.application.config.x.ses_marketing.fetch(:"channel_#{account.id}")
  end

  def run(origin, browser)
    IO.popen({ "RELAYMILL_BROWSER_ORIGIN" => origin }, browser, "r+") do |pipe|
      pipe.sync = true
      with_certificate do
        checkpoint(pipe, "wrong") do
          @attempt = DeliveryAttempt.sole
          @identity = ChannelIdentity.find(@attempt.delivery.channel_identity_id)
          raise unless @identity.address == "birch@example.test" && @attempt.outcome == "unknown"

          raise unless BroadcastApproval.sole.status == "approved" && @attempt.delivery.status == "unknown"

          SubmitMarketingDeliveriesJob.perform_now
          raise unless DeliveryAttempt.sole == @attempt && !@attempt.delivery.reload.retryable?

          post_notification(receipt("Send").deep_merge("mail" => { "destination" => [ "alder@example.test" ] }))
          raise unless response.status == 422 && DeliveryReceipt.none? && @attempt.delivery.reload.status == "unknown"
        end
        %w[accept duplicate].each do |step|
          checkpoint(pipe, step) do
            post_notification(receipt("Send"), id: "late-acceptance")
            raise unless response.status == 204 && @attempt.delivery.reload.status == "provider_accepted" &&
              @attempt.delivery_receipts.reload.sole.event == "provider_accepted"
          end
        end
        checkpoint(pipe, "deliver") do
          post_notification(receipt("Delivery"))
          raise unless response.status == 204
        end
      end
      pipe.each_line { |line| puts line }
    end
    return false unless $?.success?

    raise unless BroadcastApproval.sole.status == "revoked"

    blocked = Delivery.where(status: "suppressed").sole
    raise unless Delivery.count == 2 && blocked.suppression_reason == "unsubscribed" && blocked.delivery_attempts.empty? &&
      ChannelIdentity.find(blocked.channel_identity_id).address == "alder@example.test" && ContactTopicOptOut.count == 1 &&
      DeliveryAttempt.sole == @attempt && @attempt.reload.outcome == "unknown" && @attempt.delivery.status == "delivered" &&
      @attempt.delivery_receipts.order(:id).pluck(:event) == %w[provider_accepted delivered]

    true
  end

  private

  def checkpoint(pipe, name)
    raise "Missing browser checkpoint #{name}" unless pipe.gets&.chomp == name

    yield
    pipe.puts "ok"
  end
end
