class ChannelIdentity < ApplicationRecord
  CHANNELS = { "email" => "Email", "feishu" => "Feishu", "wecom" => "WeCom", "slack" => "Slack",
    "phone" => "Phone", "dingtalk" => "DingTalk", "telegram" => "Telegram" }.freeze
  belongs_to :workspace
  belongs_to :contact, inverse_of: :channel_identities
  has_many :marketing_permissions
  encrypts :address
  validates :channel_type, inclusion: { in: CHANNELS.keys }
  validates :address, presence: true, length: { maximum: 320 }, format: { without: /[[:cntrl:]]/ }
  validates :address, format: { with: URI::MailTo::EMAIL_REGEXP }, if: -> { channel_type == "email" }
  validates :address, format: { with: /\A\+[1-9]\d{1,14}\z/ }, if: -> { channel_type == "phone" }
  before_validation :prepare_address

  before_update :advance_address_version, if: -> { will_save_change_to_address_digest? || will_save_change_to_contact_id? }

  after_update :stop_sequences, if: -> { saved_change_to_address_version? || (saved_change_to_subscribed? && !subscribed?) }
  before_destroy :stop_sequences

  def topic_opted_out?(topic)
    topics = [ topic, TopicUnsubscribe::ALL_TOPICS ]
    ContactTopicOptOut.for_identity(self).exists?(topic: topics) || Suppression.for_identity(self).exists?(topic: topics)
  end

  def recipient_status(topic:, version:)
    return :address_changed unless address_version == version
    self.class.recipient_statuses([ self ], topic: topic).fetch(id)
  end

  # Read one workspace and channel at a time. A draft preview and a fresh
  # submission use the same rules. Never carry the results into delivery.
  def self.recipient_statuses(identities, topic:)
    return {} if identities.empty?

    scope = identities.first.slice(:workspace_id, :channel_type)
    raise ArgumentError unless identities.all? { |identity| identity.persisted? && identity.slice(:workspace_id, :channel_type) == scope }

    topics = [ topic, TopicUnsubscribe::ALL_TOPICS ]
    digests = identities.map(&:address_digest)
    blocked = AddressSuppression.where(scope).where(address_digest: digests).pluck(:address_digest).to_set
    withdrawn = Suppression.where(scope).where(address_digest: digests, topic: topics).pluck(:address_digest).to_set
    opted_out = ContactTopicOptOut.where(scope).where(contact_id: identities.map(&:contact_id), topic: topics).pluck(:contact_id).to_set
    statuses = identities.to_h do |identity|
      status = if blocked.include?(identity.address_digest)
        :suppressed
      elsif withdrawn.include?(identity.address_digest) || opted_out.include?(identity.contact_id)
        :unsubscribed
      else
        :no_permission
      end
      [ identity.id, status ]
    end
    candidates = identities.select { |identity| identity.subscribed? && statuses.fetch(identity.id) == :no_permission }
    grants = MarketingPermission.where(channel_identity_id: candidates.map(&:id), topic: topic)
      .pluck(:channel_identity_id, :address_version).to_set
    candidates.each do |identity|
      statuses[identity.id] = :permission_recorded if grants.include?([ identity.id, identity.address_version ])
    end
    statuses
  end

  def normalized_address
    value = address&.strip
    channel_type == "email" ? value&.downcase : value
  end

  # A bookmarked lookup must not highlight a replacement address.
  def lookup_anchor
    "channel-identity-#{id}-v#{address_version}"
  end

  def self.digest_for(workspace_id, channel_type, address)
    key = Rails.application.key_generator.generate_key("relaymill/contact-address-index/v1", 32)
    # Raw SQLite clients bind binary strings as BLOBs. Match the stored TEXT
    # both immediately after an update and after reloading the identity.
    OpenSSL::HMAC.hexdigest("SHA256", key, [ workspace_id, channel_type, address ].to_json).encode(Encoding::UTF_8)
  end

  private

  def stop_sequences
    SequenceEnrollment.open_records.where(channel_identity_id: id).update_all(status: "stopped", reason: "identity_changed", updated_at: Time.current)
  end

  def advance_address_version
    self.address_version = address_version_in_database + 1
    self.subscribed = false
  end

  def prepare_address
    self.address = normalized_address
    self.address_digest = self.class.digest_for(workspace_id, channel_type, address)
  end
end
