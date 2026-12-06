class Contact < ApplicationRecord
  belongs_to :workspace
  has_many :channel_identities, inverse_of: :contact, dependent: :destroy
  encrypts :email, deterministic: true
  validates :locale, inclusion: { in: %w[en zh-CN] }
  validates :name, length: { maximum: 255 }
  validate :has_identifier

  def build_identity(channel_type:, address:)
    identity = channel_identities.build(workspace: workspace, channel_type: channel_type, address: address)
    if channel_type == "email" && email.blank?
      self.email = identity.normalized_address
      self.email_domain = email&.split("@")&.last
    end
    identity
  end

  def topic_opt_outs
    identities = channel_identities.to_a
    by_address = Suppression.where(workspace_id: workspace_id, address_digest: identities.map(&:address_digest)).group_by(&:address_digest)
    by_channel = ContactTopicOptOut.where(workspace_id: workspace_id, contact_id: id).group_by(&:channel_type)
    identities.to_h do |identity|
      topics = Array(by_channel[identity.channel_type]) + Array(by_address[identity.address_digest])
      [ identity.address_digest, topics.map(&:topic).uniq.sort ]
    end
  end

  def display_name
    name.presence || email.presence || "Contact ##{id}"
  end

  private

  def has_identifier
    errors.add(:base, "An identity is required") if email.blank? && external_id.blank? && channel_identities.empty?
  end
end
