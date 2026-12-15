class DeliveryAttempt < ApplicationRecord
  belongs_to :delivery
  has_many :delivery_receipts
  attr_readonly :delivery_id, :reference, :address_digest, :topic_arn, :started_at, :retry_of_id, :authorized_by_id, :unsubscribe_digest

  def confirmed_rejection?
    return false if provider_message_id
    if outcome == "unknown" && !topic_arn.empty? && delivery.sequence_enrollment_id
      return delivery_receipts.exists?(event: %w[not_accepted/MessageRejected not_accepted/TooManyRequestsException not_accepted/SendingPausedException])
    end
    return false unless outcome == "failed" && responded_at

    if topic_arn.empty?
      %w[SMTP-450 SMTP-451 SMTP-452].include?(rejection_code)
    else
      %w[MessageRejected TooManyRequestsException SendingPausedException].include?(rejection_code)
    end
  end

  def record_response!(result, message_id, rejection_code: nil)
    delivery.with_lock do
      reload
      return if responded_at || (provider_message_id && message_id && provider_message_id != message_id)

      # A signed event may have supplied the ID even when the SDK returned none.
      update!(outcome: result, provider_message_id: provider_message_id || message_id,
        rejection_code: (rejection_code if result == "failed"), responded_at: Time.current)
      delivery.update!(status: result) if delivery.status == "unknown"
      Sequences::Progress.reconcile!(delivery) if delivery.sequence_enrollment_id
    end
  rescue ActiveRecord::RecordNotUnique
    # The unique index owns the race between a provider response and a
    # signed event. Only a collision with a different attempt is inconclusive.
    raise unless result == "provider_accepted" && message_id && !topic_arn.empty? &&
      DeliveryAttempt.where.not(id: id).exists?(topic_arn: topic_arn, provider_message_id: message_id)

    # Record the response without resubmitting or disturbing the other owner.
    record_response!("unknown", nil)
  end
end
