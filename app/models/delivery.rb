class Delivery < ApplicationRecord
  belongs_to :broadcast
  belongs_to :broadcast_approval
  has_many :delivery_attempts, -> { order(:id) }
  scope :ready_for_submission, -> { where(marketing: true, status: "claiming") }
  attr_readonly :workspace_id, :broadcast_id, :broadcast_approval_id, :channel_account_id,
    :contact_id, :channel_type, :channel_identity_id, :address_version, :marketing

  def delivery_attempt
    delivery_attempts.last
  end

  def retryable?
    marketing? && status == "failed" && delivery_attempts.any? && delivery_attempts.all? do |attempt|
      attempt.confirmed_rejection? && attempt.unsubscribed_at.nil?
    end
  end
end
