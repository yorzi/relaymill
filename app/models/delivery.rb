class Delivery < ApplicationRecord
  belongs_to :broadcast
  belongs_to :broadcast_approval
  has_one :delivery_attempt
  scope :ready_for_submission, -> { where(marketing: true, status: "claiming") }
  attr_readonly :workspace_id, :broadcast_id, :broadcast_approval_id, :channel_account_id,
    :contact_id, :channel_type, :channel_identity_id, :address_version, :marketing
end
