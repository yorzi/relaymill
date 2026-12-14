module Broadcasts
  class SubmitDelivery
    RetryRequest = Data.define(:attempt_id, :user)
    private_constant :RetryRequest

    def self.call(delivery)
      new(delivery).submit
    end

    def self.retry_failed(delivery, attempt_id:, user:)
      new(delivery, request: RetryRequest.new(attempt_id, user)).submit
    end

    def initialize(delivery, request: nil)
      @delivery = delivery
      @request = request
    end

    def submit
      OutboundCalls.check_transactions!
      submission = claim
      return unless submission

      attempt, account, payload = submission
      sender = RelayMill::Senders::Registry.fetch(account.provider)
      result, message_id, rejection = sender.submit_marketing(account: account, payload: payload)
      attempt.record_response!(result, message_id, rejection_code: rejection)
      attempt
    end

    def claim
      return if Broadcasts.dispatch_paused?

      @delivery.with_lock do
        if @request
          return unless authorized_retry?
        else
          return unless @delivery.marketing? && @delivery.status == "claiming" && !@delivery.delivery_attempts.exists?
        end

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
        return if @request && @delivery.delivery_attempt.address_digest != identity.address_digest

        token = TopicUnsubscribe.issue(identity, topic: broadcast.topic)
        reference = SecureRandom.uuid
        consent = TrackingConsent.for_approval(approval, identity)
        message = MarketingMessage.render(broadcast, identity, profile, unsubscribe_token: token, reference: reference, consent: consent)
        # Persist the uncertain outcome before leaving the transaction. A crash
        # after this point must never turn the same attempt back into a claim.
        payload = { from_email_address: account.from_address, destination: { to_addresses: [ identity.address ] },
          content: { simple: message } }
        unless account.smtp?
          payload[:configuration_set_name] = profile.fetch("configuration_set")
          payload[:email_tags] = [ { name: "relaymill_attempt", value: reference } ]
        end
        @delivery.update!(status: "unknown")
        attempt = @delivery.delivery_attempts.create!(reference: reference, outcome: "unknown", started_at: Time.current,
          unsubscribe_digest: TopicUnsubscribe.digest(token), retry_of_id: @request&.attempt_id, authorized_by_id: @request&.user&.id,
          address_digest: identity.address_digest, topic_arn: account.smtp? ? "" : profile.fetch("topic_arn"))
        [ attempt, account, payload ]
      rescue ContactText::Invalid
        @delivery.update!(status: "failed") unless @request
        nil
      end
    end

    private

    def authorized_retry?
      membership = Membership.find_by(workspace_id: @delivery.workspace_id, user: @request.user)
      raise BroadcastApproval::Forbidden unless membership&.can_retry_delivery?

      @delivery.retryable? && @delivery.delivery_attempt.id.to_s == @request.attempt_id.to_s
    end

    def suppress(reason)
      # A denied retry never replaces the original result with a new state.
      return if @request

      @delivery.update!(status: "suppressed", suppression_reason: reason.to_s)
      nil
    end
  end
end
