class ClickEvent < EngagementEvent
  scope :links, -> { where.not(broadcast_link_id: nil) }
  scope :probes, -> { where(broadcast_link_id: nil) }
end
