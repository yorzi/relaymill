class ExpireEngagementEventsJob < ApplicationJob
  def perform
    cutoff = Time.current
    expired = TrackingConsent.where(retain_until: ..cutoff).or(TrackingConsent.where.not(revoked_at: nil))
    EngagementEvent.where(tracking_consent_id: expired.select(:id)).in_batches.delete_all
  end
end
