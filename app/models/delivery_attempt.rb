class DeliveryAttempt < ApplicationRecord
  belongs_to :delivery
  has_many :delivery_receipts
  attr_readonly :delivery_id, :reference, :address_digest, :topic_arn, :started_at

  def record_response!(result, message_id)
    delivery.with_lock do
      reload
      # A signed event can arrive before the SDK returns.
      return if responded_at || (provider_message_id && provider_message_id != message_id)

      update!(outcome: result, provider_message_id: message_id, responded_at: Time.current)
      delivery.update!(status: result) if delivery.status == "unknown"
    end
  end
end
