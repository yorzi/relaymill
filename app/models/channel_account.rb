class ChannelAccount < ApplicationRecord
  SES_REGIONS = %w[us-east-1 us-west-2 eu-west-1 eu-central-1 ap-southeast-1 ap-northeast-1].freeze
  belongs_to :workspace
  serialize :credentials, coder: JSON, type: Hash
  encrypts :credentials
  normalizes :from_address, with: ->(address) { address.strip }
  validates :provider, inclusion: { in: %w[aws_ses smtp] }
  validates :region, inclusion: { in: SES_REGIONS }, unless: :smtp?
  validates :region, inclusion: { in: [ "" ] }, if: :smtp?
  validates :reply_to, absence: true, unless: :smtp?
  validates :reply_to, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }, allow_nil: true
  validates :from_address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }
  after_update :invalidate_sequence_approvals, if: :saved_change_to_updated_at?
  after_update :invalidate_sender_approvals, if: :sender_changed?
  validate :require_ses_credentials, unless: :smtp?
  validate :require_smtp_binding, if: :smtp?

  def smtp?
    provider == "smtp"
  end

  def sender_label
    smtp? ? "#{from_address} · SMTP" : from_address
  end

  def sender_snapshot
    smtp? ? slice(:provider, :from_address, :reply_to).merge("channel_revision" => updated_at.utc.iso8601(6)) : slice(:provider, :region, :from_address)
  end

  private

  def sender_changed?
    (saved_changes.keys & %w[from_address provider region reply_to]).any? || (smtp? && saved_change_to_credentials?)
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
