module Broadcasts
  class SubmitDelivery
    RetryRequest = Data.define(:attempt_id, :user)
    private_constant :RetryRequest

    def self.call(delivery, audience_cache: nil)
      new(delivery, audience_cache: audience_cache).submit
    end

    def self.retry_failed(delivery, attempt_id:, user:)
      new(delivery, request: RetryRequest.new(attempt_id, user)).submit
    end

    def initialize(delivery, request: nil, audience_cache: nil)
      @audience_cache = audience_cache
      @delivery = delivery
      @request = request
    end

    def submit
      MarketingSubmission.submit(audience_cache: @audience_cache) { claim }
    end

    def claim
      return if Broadcasts.dispatch_paused?

      @delivery.with_lock do
        return unless @delivery.broadcast_id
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

        checks = approval.check_frozen_recipients!(only_contact_id: @delivery.contact_id, audience_cache: @audience_cache)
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

        MarketingSubmission.prepare(@delivery, broadcast, identity, profile, consent: TrackingConsent.for_approval(approval, identity),
          previous: (@delivery.delivery_attempt if @request), operator: @request&.user)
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
