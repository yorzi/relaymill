class ChannelIdentity < ApplicationRecord
  CHANNELS = { "email" => "Email", "feishu" => "Feishu", "wecom" => "WeCom", "slack" => "Slack",
    "phone" => "Phone", "dingtalk" => "DingTalk", "telegram" => "Telegram" }.freeze
  belongs_to :workspace
  belongs_to :contact, inverse_of: :channel_identities
  encrypts :address
  validates :channel_type, inclusion: { in: CHANNELS.keys }
  validates :address, presence: true, length: { maximum: 320 }, format: { without: /[[:cntrl:]]/ }
  validates :address, format: { with: URI::MailTo::EMAIL_REGEXP }, if: -> { channel_type == "email" }
  validates :address, format: { with: /\A\+[1-9]\d{1,14}\z/ }, if: -> { channel_type == "phone" }
  before_validation :prepare_address

  def normalized_address
    value = address&.strip
    channel_type == "email" ? value&.downcase : value
  end

  private

  def prepare_address
    self.address = normalized_address
    key = Rails.application.key_generator.generate_key("relaymill/contact-address-index/v1", 32)
    self.address_digest = OpenSSL::HMAC.hexdigest("SHA256", key, [ workspace_id, channel_type, address ].to_json)
  end
end
