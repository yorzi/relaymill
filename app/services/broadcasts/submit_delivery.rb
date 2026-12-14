module Broadcasts
  class SubmitDelivery
    def self.call(delivery)
      OutboundCalls.check_transactions!
      submission = new(delivery).claim
      return unless submission

      attempt, account, payload = submission
      sender = RelayMill::Senders::Registry.fetch(account.provider)
      result, message_id = sender.submit_marketing(account: account, payload: payload)
      attempt.record_response!(result, message_id)
    end

    def initialize(delivery)
      @delivery = delivery
    end

    def claim
      return if Broadcasts.dispatch_paused?

      @delivery.with_lock do
        return unless @delivery.marketing? && @delivery.status == "claiming"

        approval = @delivery.broadcast_approval
        broadcast = approval.broadcast
        profile = approval.intent["marketing"]
        unless profile && approval.schedule_state == "sending" && broadcast.scheduled_at && broadcast.scheduled_at <= Time.current
          return suppress(:inactive_schedule)
        end

        checks = approval.check_frozen_recipients!(only_contact_id: @delivery.contact_id)
        return suppress(:approval_invalid) unless checks

        recipient = checks.find do |row|
          row[:contact_id].to_i == @delivery.contact_id && row[:identity_id].to_i == @delivery.channel_identity_id &&
            row[:version].to_i == @delivery.address_version
        end
        account = broadcast.channel_account
        unless recipient && account.id == @delivery.channel_account_id && broadcast.id == @delivery.broadcast_id &&
            account.workspace_id == @delivery.workspace_id && broadcast.channel_type == @delivery.channel_type
          return suppress(:target_mismatch)
        end
        return suppress(recipient[:status]) unless recipient[:status] == :permission_recorded

        identity = BroadcastRecipient.frozen_identity(broadcast, @delivery.contact_id, @delivery.channel_identity_id)
        message = MarketingMessage.render(broadcast, identity, profile)
        # Persist the uncertain outcome before leaving the transaction. A crash
        # after this point must never turn the same attempt back into a claim.
        reference = SecureRandom.uuid
        payload = { from_email_address: account.from_address, destination: { to_addresses: [ identity.address ] },
          content: { simple: message } }
        unless account.smtp?
          payload[:configuration_set_name] = profile.fetch("configuration_set")
          payload[:email_tags] = [ { name: "relaymill_attempt", value: reference } ]
        end
        @delivery.update!(status: "unknown")
        attempt = @delivery.create_delivery_attempt!(reference: reference, outcome: "unknown", started_at: Time.current,
          address_digest: identity.address_digest, topic_arn: account.smtp? ? "" : profile.fetch("topic_arn"))
        [ attempt, account, payload ]
      rescue ContactText::Invalid
        @delivery.update!(status: "failed")
        nil
      end
    end

    private

    def suppress(reason)
      @delivery.update!(status: "suppressed", suppression_reason: reason.to_s)
      nil
    end
  end
end
