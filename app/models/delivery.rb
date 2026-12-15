class Delivery < ApplicationRecord
  belongs_to :broadcast, optional: true
  belongs_to :broadcast_approval, optional: true
  belongs_to :sequence_enrollment, optional: true
  belongs_to :sequence_version, optional: true
  belongs_to :sequence_step, optional: true
  has_many :delivery_attempts, -> { order(:id) }
  scope :ready_for_submission, -> { where(marketing: true, status: "claiming").where.not(broadcast_id: nil) }
  after_update_commit :report_settled_broadcast, if: :saved_change_to_status?
  attr_readonly :sequence_enrollment_id, :sequence_step_id, :sequence_version_id, :workspace_id, :broadcast_id, :broadcast_approval_id, :channel_account_id,
    :contact_id, :channel_type, :channel_identity_id, :address_version, :marketing

  def sender_snapshot
    return broadcast_approval.sender if broadcast_id

    sequence_version.intent.fetch("steps").find { |row| row["position"] == sequence_step.position }&.fetch("sender")
  end

  def delivery_attempt
    delivery_attempts.last
  end

  def retryable?
    marketing? && status == "failed" && delivery_attempts.any? && delivery_attempts.all? do |attempt|
      attempt.confirmed_rejection? && attempt.unsubscribed_at.nil?
    end
  end

  private

  def report_settled_broadcast
    return unless broadcast_id && marketing? && status_before_last_save.in?(%w[claiming unknown])
    return if status.in?(%w[claiming unknown])

    RelayMill::Reviews.processed(broadcast_id, broadcast_approval_id)
  end
end
