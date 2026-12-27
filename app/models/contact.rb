class Contact < ApplicationRecord
  belongs_to :workspace
  has_many :channel_identities, inverse_of: :contact, dependent: :destroy
  before_destroy(prepend: true) { ContactDeletion.record!(id) }
  encrypts :email, deterministic: true
  validates :locale, inclusion: { in: %w[en zh-CN] }
  validates :name, length: { maximum: 255 }
  before_validation :bind_primary_email, on: :create
  after_update :check_sequence_membership
  validate :has_identifier
  validate :primary_email_available, on: :create

  def build_identity(channel_type:, address:)
    identity = channel_identities.build(workspace: workspace, channel_type: channel_type, address: address)
    if channel_type == "email" && email.blank?
      self.email = identity.normalized_address
      self.email_domain = email&.split("@")&.last
    end
    identity
  end

  def topic_opt_outs
    topic_opt_out_groups.transform_values { |groups| groups.values.flatten(1).sort }
  end

  # A normal withdrawal can write both records for one topic. Only the
  # contact record applies to other identities on the same channel.
  def topic_opt_out_groups
    identities = channel_identities.to_a
    by_address = Suppression.where(workspace_id: workspace_id, address_digest: identities.map(&:address_digest))
      .pluck(:address_digest, :topic).group_by(&:first)
    by_channel = ContactTopicOptOut.where(workspace_id: workspace_id, contact_id: id)
      .pluck(:channel_type, :topic).group_by(&:first).transform_values { |rows| rows.map(&:last).sort }
    identities.to_h do |identity|
      shared = by_channel.fetch(identity.channel_type, [])
      local = by_address.fetch(identity.address_digest, []).map(&:last).sort
      groups = { contact: shared, address: local - shared }.reject { |_, topics| topics.empty? }
      [ identity.address_digest, groups ]
    end
  end

  def display_name
    name.presence || email.presence || "Contact ##{id}"
  end

  # An editor and a payment connector can update the same row within one
  # timestamp. Bind the form to that data without disclosing connector fields.
  def profile_revision
    key = Rails.application.key_generator.generate_key("relaymill/contact-profile/v1", 32)
    data = [ workspace_id, cache_key_with_version, name, locale, tags, custom_attributes ]
    OpenSSL::HMAC.hexdigest("SHA256", key, JSON.generate(data))
  end

  private

  # Admin imports assign the email column directly. Keep the primary address and its
  # channel identity in the same transaction, including when validation is retried.
  def check_sequence_membership
    segments = SequenceVersion.where(workspace_id: workspace_id).where.not(segment_id: nil)
    SequenceEnrollment.open_records.where(contact_id: id, sequence_version_id: segments.select(:id)).find_each do |entry|
      reason = entry.eligibility
      entry.stop!(reason) if reason
    end
  end

  def bind_primary_email
    return if email.blank? && !@primary_from_email
    return unless @primary_from_email || channel_identities.empty?

    @primary_from_email ||= channel_identities.build(workspace: workspace, channel_type: "email")
    @primary_from_email.address = email
    self.email = @primary_from_email.normalized_address
    self.email_domain = email&.split("@")&.last
  end

  def primary_email_available
    return unless @primary_from_email
    unless @primary_from_email.valid?
      errors.add(:email, :invalid)
      return
    end
    if ChannelIdentity.exists?(workspace_id: workspace_id, channel_type: "email", address_digest: @primary_from_email.address_digest)
      errors.add(:email, "is already registered in this workspace")
    end
  end

  def has_identifier
    errors.add(:base, "An identity is required") if email.blank? && external_id.blank? && channel_identities.empty?
  end
end
