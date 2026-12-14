class TrackingConsent < ApplicationRecord
  belongs_to :marketing_permission
  belongs_to :recorded_by, class_name: "User"
  belongs_to :revoked_by, class_name: "User", optional: true
  encrypts :source
  attr_readonly :marketing_permission_id, :reference, :recorded_by_id, :source, :granted_at, :retain_until
  before_validation(on: :create) { self.reference ||= SecureRandom.uuid }
  validates :source, presence: true, length: { maximum: 300 }
  validates :granted_at, presence: true, comparison: { less_than_or_equal_to: -> { Time.current }, allow_nil: true }, on: :create
  validates :retain_until, presence: true, comparison: { greater_than: -> { Time.current }, allow_nil: true }, on: :create
  scope :active_at, ->(time) { where(revoked_at: nil, granted_at: ..time).where("tracking_consents.retain_until > ?", time) }

  # A later grant must never enable tracking on an already submitted audience.
  def self.for_approval(approval, identity)
    return unless approval.intent.dig("marketing", "track_engagement") == true
    return unless approval.intent["template_id"] == "studio_letter" && identity.channel_type == "email"

    permission = identity.marketing_permissions.where(topic: approval.intent.fetch("topic"), address_version: identity.address_version)
    active_at(Time.current).where(marketing_permission_id: permission.select(:id), created_at: ..approval.created_at).first
  end

  def revoke!(user)
    with_lock do
      return if revoked_at

      update!(revoked_at: Time.current, revoked_by: user)
      EngagementEvent.where(tracking_consent_id: id).delete_all
    end
  end
end
