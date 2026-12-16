class SequenceStep < ApplicationRecord
  FIELDS = %w[channel_account_id topic subject body_markdown email_format offset_minutes expires_minutes].freeze
  belongs_to :sequence_version
  belongs_to :channel_account
  attr_readonly :sequence_version_id, :sequence_id, :workspace_id, :position, *FIELDS
  validates :topic, format: { with: MarketingPermission::TOPIC }
  validates :email_format, inclusion: { in: %w[plain_text studio_letter] }
  validates :subject, presence: true, length: { maximum: 250 }, format: { without: /[[:cntrl:]]/ }
  validates :body_markdown, presence: true, length: { maximum: 100_000 }
  validates :offset_minutes, numericality: { only_integer: true, in: 0..52_560_000 }
  validates :expires_minutes, numericality: { only_integer: true, greater_than: :offset_minutes, less_than_or_equal_to: 52_560_000 }, allow_nil: true
  validate :valid_copy

  def snapshot
    account = channel_account
    raise SequenceVersion::Invalid unless account&.workspace_id == workspace_id && !account.extension_sender?
    profile = Broadcasts::MarketingProfile.for(account)
    raise SequenceVersion::Invalid unless profile

    attributes.slice(*FIELDS, "position").merge("sender" => account.sender_snapshot,
      "profile" => profile, "template_revision" => (Broadcasts::StudioLetter::REVISION if email_format == "studio_letter"))
  end

  def preview
    reader = Struct.new(:name, :locale).new("Sample reader", "en")
    identity = Struct.new(:address, :contact).new("preview@example.test", reader)
    Broadcasts::EmailMessage.render(self, identity)
  end

  private

  def valid_copy
    Broadcasts::ContactText.new(subject)
    Broadcasts::ContactText.new(body_markdown)
  rescue Broadcasts::ContactText::Invalid
    errors.add(:body_markdown, :invalid)
  end
end
