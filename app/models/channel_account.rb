class ChannelAccount < ApplicationRecord
  SES_REGIONS = %w[us-east-1 us-west-2 eu-west-1 eu-central-1 ap-southeast-1 ap-northeast-1].freeze
  belongs_to :workspace
  serialize :credentials, coder: JSON, type: Hash
  encrypts :credentials
  normalizes :from_address, with: ->(address) { address.strip }
  validates :provider, inclusion: { in: %w[aws_ses] }
  validates :region, inclusion: { in: SES_REGIONS }
  validates :from_address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }
  validate :require_ses_credentials

  private

  def require_ses_credentials
    %w[access_key_id secret_access_key].each do |field|
      value = credentials[field]
      errors.add(:credentials, :invalid) unless value.is_a?(String) && value.match?(/\A[!-~]{1,256}\z/)
    end
  end
end
