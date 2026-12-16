module Broadcasts
  # Provider adapters authenticate and normalize the event before entering
  # this transaction. The route and the frozen sender belong to the attempt.
  class ProviderReceipt
    PRIORITY = %w[unknown provider_accepted delivered bounced complained].freeze

    def self.record(account:, route:, notification_id:, message_id:, reference:, from:, to:, status:, occurred_at: nil)
      return false unless route.present? && notification_id.present? && message_id.present? &&
        PRIORITY.drop(1).include?(status) && to.is_a?(String)
      scope = DeliveryAttempt.joins(:delivery).where(topic_arn: route,
        deliveries: { channel_account_id: account.id, workspace_id: account.workspace_id, marketing: true })
      attempt = reference ? scope.find_by(reference: reference) : scope.find_by(provider_message_id: message_id)
      return false unless attempt && attempt.delivery.sender_snapshot&.fetch("from_address", nil) == from
      digest = ChannelIdentity.digest_for(account.workspace_id, "email", to.strip.downcase)
      return false unless digest == attempt.address_digest

      delivery = attempt.delivery
      delivery.with_lock do
        attempt.reload
        return false if attempt.provider_message_id && attempt.provider_message_id != message_id
        # A verified event can contradict a local rejection, even on an
        # earlier attempt. Keep the original response but close the retry path.
        return false unless delivery.status == "failed" || PRIORITY.include?(delivery.status)
        return true if attempt.delivery_receipts.exists?(notification_id: notification_id)

        attempt.update!(provider_message_id: message_id) unless attempt.provider_message_id
        receipt = attempt.delivery_receipts.create!(notification_id: notification_id, event: status, received_at: Time.current)
        if %w[bounced complained].include?(status)
          AddressSuppression.insert_all([ { workspace_id: account.workspace_id, channel_type: "email",
            address_digest: digest, reason: status == "bounced" ? "hard_bounce" : "complaint" } ],
            unique_by: :index_address_suppressions_on_target)
          SequenceEnrollment.suppress!(account.workspace_id, digest)
        end
        delivery.update!(status: status) if delivery.status == "failed" || PRIORITY.index(status) > PRIORITY.index(delivery.status)
        if delivery.sequence_enrollment_id
          Sequences::Progress.reconcile!(delivery)
        elsif status == "delivered" && account.ses?
          Sequences::Enroll.from_receipt(receipt, occurred_at)
        end
        true
      end
    rescue ActiveRecord::RecordNotUnique
      false
    end
  end
end
