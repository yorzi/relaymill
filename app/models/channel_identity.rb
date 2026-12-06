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

  def topic_opted_out?(topic)
    ContactTopicOptOut.for_identity(self).exists?(topic: topic) || Suppression.for_identity(self).exists?(topic: topic)
  end

  def recipient_status(topic:, version:)
    return :address_changed unless address_version == version
    return :suppressed if AddressSuppression.for_identity(self).exists?
    return :unsubscribed if topic_opted_out?(topic)
    return :no_permission unless subscribed? && marketing_permissions.exists?(topic: topic, address_version: version)

    :permission_recorded
  end

  def normalized_address
    value = address&.strip
    channel_type == "email" ? value&.downcase : value
  end

  private

  def advance_address_version
    self.address_version = address_version_in_database + 1
    self.subscribed = false
  end

  def prepare_address
    self.address = normalized_address
    key = Rails.application.key_generator.generate_key("relaymill/contact-address-index/v1", 32)
    self.address_digest = OpenSSL::HMAC.hexdigest("SHA256", key, [ workspace_id, channel_type, address ].to_json)
  end
end
