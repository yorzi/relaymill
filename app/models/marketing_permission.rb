class MarketingPermission < ApplicationRecord
  TOPIC = /\A[a-z0-9][a-z0-9_-]{0,79}\z/
  belongs_to :channel_identity
  belongs_to :recorded_by, class_name: "User"
  encrypts :source
  validates :topic, format: { with: TOPIC }
  validates :source, presence: true, length: { maximum: 300 }
  validates :granted_at, presence: true, comparison: { less_than_or_equal_to: -> { Time.current }, allow_nil: true }
end
