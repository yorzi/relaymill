class ChannelAccount < ApplicationRecord
  CAMPAIGN_SENDERS = %w[aws_ses smtp].freeze
  scope :campaign_senders, -> { where(provider: CAMPAIGN_SENDERS) }
  SES_REGIONS = %w[us-east-1 us-west-2 eu-west-1 eu-central-1 ap-southeast-1 ap-northeast-1].freeze
  belongs_to :workspace
  serialize :credentials, coder: JSON, type: Hash
  encrypts :credentials
  normalizes :from_address, with: ->(address) { address.strip }
  validates :region, inclusion: { in: SES_REGIONS }, if: :ses?
  validates :region, inclusion: { in: [ "" ] }, unless: :ses?
  validates :reply_to, absence: true, unless: :smtp?
  validates :reply_to, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }, allow_nil: true
  validates :from_address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }
  after_update :invalidate_sequence_approvals, if: :saved_change_to_updated_at?
  after_update :invalidate_sender_approvals, if: :sender_changed?
  validate :require_ses_credentials, if: :ses?
  validate :require_smtp_binding, if: :smtp?
  validate :require_test_binding, if: :extension_sender?

  def ses?
    provider == "aws_ses"
  end

  def extension_sender?
    !CAMPAIGN_SENDERS.include?(provider)
  end

  def diagnostic_only?
    extension_sender? && !Broadcasts::MarketingProfile.for(self)
  rescue BroadcastApproval::InvalidSubmission
    true
  end

  def test_sender_available?
    return true unless extension_sender?

    sender = RelayMill::Senders::Registry.fetch(provider)
    (sender.respond_to?(:setup_test) || sender.respond_to?(:test_message)) &&
      sender.respond_to?(:valid_binding?) && sender.valid_binding?(self)
  rescue KeyError, ActiveRecord::Encryption::Errors::Base
    false
  end

  # A provider may only be able to send an approved setup template.
  def draft_sender?
    !extension_sender? || RelayMill::Senders::Registry.fetch(provider).respond_to?(:test_message)
  rescue KeyError
    false
  end

  def extension_marketing_settings
    return unless persisted? && extension_sender? && draft_sender? && test_sender_available?

    sender = RelayMill::Senders::Registry.fetch(provider)
    return unless sender.respond_to?(:marketing_settings) && sender.respond_to?(:submit_marketing)

    settings = sender.marketing_settings(self)
    settings if settings.is_a?(Hash)
  end

  def smtp?
    provider == "smtp"
  end

  def self.provider_name(provider, full: false)
    case provider
    when "aws_ses" then full ? "Amazon SES" : "SES"
    when "smtp" then "SMTP"
    else
      sender = RelayMill::Senders::Registry.fetch(provider)
      sender.respond_to?(:display_name) ? sender.display_name : provider.to_s.humanize
    end
  rescue KeyError
    provider.to_s.humanize
  end

  def sender_label
    return I18n.t("channel_tests.diagnostic", address: from_address, provider: self.class.provider_name(provider)) if diagnostic_only?
    return "#{from_address} · #{self.class.provider_name(provider)}" if extension_sender?

    smtp? ? "#{from_address} · SMTP" : from_address
  end

  def sender_snapshot
    ses? ? slice(:provider, :region, :from_address) : slice(:provider, :from_address, :reply_to).merge("channel_revision" => updated_at.utc.iso8601(6))
  end

  private

  def sender_changed?
    (saved_changes.keys & %w[from_address provider region reply_to]).any? || (!ses? && saved_change_to_credentials?)
  end

  def require_test_binding
    errors.add(:provider, :invalid) unless test_sender_available?
  end

  def require_smtp_binding
    errors.add(:credentials, :invalid) unless RelayMill::Senders::SmtpSettings.for_account(self)
  end

  def invalidate_sequence_approvals
    versions = SequenceVersion.current.where(workspace_id: workspace_id)
    steps = SequenceStep.where(channel_account_id: id)
    versions.where(source_account_id: id).or(versions.where(id: steps.select(:sequence_version_id))).find_each(&:supersede!)
  end

  def invalidate_sender_approvals
    BroadcastApproval.current.where(broadcast_id: Broadcast.where(channel_account_id: id)).update_all(status: "superseded", updated_at: Time.current)
  end

  def require_ses_credentials
    %w[access_key_id secret_access_key].each do |field|
      value = credentials[field]
      errors.add(:credentials, :invalid) unless value.is_a?(String) && value.match?(/\A[!-~]{1,256}\z/)
    end
  end
end
