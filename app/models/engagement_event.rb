class EngagementEvent < ApplicationRecord
  belongs_to :delivery_attempt
  belongs_to :tracking_consent
  belongs_to :broadcast_link, optional: true
  scope :retained, ->(time) { where(tracking_consent_id: TrackingConsent.active_at(time).select(:id)) }
end
