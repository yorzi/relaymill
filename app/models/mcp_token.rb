class McpToken < ApplicationRecord
  belongs_to :membership
  belongs_to :workspace
  belongs_to :user
  attr_readonly :membership_id, :workspace_id, :user_id, :token_digest, :writable, :expires_at

  scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }

  def self.issue!(membership, writable:)
    membership.with_lock do
      raise ActiveRecord::RecordNotFound if writable && membership.role == "viewer"
      raw = "rm_" + SecureRandom.urlsafe_base64(32)
      create!(membership: membership, workspace: membership.workspace, user: membership.user, token_digest: Digest::SHA256.hexdigest(raw),
        writable: writable, expires_at: 30.days.from_now)
      raw
    end
  end

  def self.authenticate(raw)
    return unless raw.is_a?(String) && raw.match?(/\Arm_[A-Za-z0-9_-]{43}\z/)

    active.joins(:membership).find_by(token_digest: Digest::SHA256.hexdigest(raw))
  end

  def write_allowed?
    writable? && %w[admin editor].include?(membership.role)
  end
end
