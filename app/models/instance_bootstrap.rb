class InstanceBootstrap < ApplicationRecord
  class Unavailable < StandardError; end

  belongs_to :operator, class_name: "User", optional: true

  def self.issue!
    token = SecureRandom.urlsafe_base64(32)
    transaction do
      grant = find_or_initialize_by(id: 1)
      raise Unavailable if grant.operator_id?
      grant.update!(token_digest: Digest::SHA256.hexdigest(token), expires_at: 15.minutes.from_now)
    end
    token
  end

  def self.claim!(token:, email_address:, password:, workspace_name:, locale: "en")
    transaction do
      grant = find_by(id: 1, operator_id: nil, token_digest: Digest::SHA256.hexdigest(token))
      raise Unavailable unless grant && grant.expires_at.future?
      user = User.create!(email_address: email_address, password: password, locale: locale)
      workspace = Workspace.create!(name: workspace_name)
      workspace.memberships.create!(user: user, role: "admin")
      grant.update!(operator: user, token_digest: nil)
      user
    end
  end
end
