class Broadcast < ApplicationRecord
  class InvalidRecipient < StandardError; end
  class AddressChanged < InvalidRecipient; end

  CONTENT_FIELDS = %w[subject body_markdown scheduled_at segment_id channel_account_id email_format].freeze

  belongs_to :segment, optional: true
  belongs_to :channel_account, optional: true
  belongs_to :workspace
  validates :email_format, inclusion: { in: %w[plain_text studio_letter] }
  validates :subject, length: { maximum: 250 }
  validates :body_markdown, length: { maximum: 100_000 }
  has_many :broadcast_approvals
  after_update :supersede_approvals, if: -> { (saved_changes.keys & CONTENT_FIELDS).any? }
  has_many :broadcast_recipients
  validates :name, presence: true, length: { maximum: 160 }
  validates :topic, format: { with: MarketingPermission::TOPIC }
  validates :channel_type, inclusion: { in: [ "email" ] }
  attr_readonly :workspace_id, :channel_type, :topic

  has_many :deliveries
  validate :check_message_templates, if: -> { will_save_change_to_subject? || will_save_change_to_body_markdown? }
  validate :preserve_started_content, on: :update

  def started?
    broadcast_approvals.exists?(schedule_state: "sending")
  end

  def status
    if (dispatch = broadcast_approvals.find_by(schedule_state: "sending"))
      return self.class.submission_status(dispatch, dispatch.delivery_rows.distinct.pluck(:status))
    end
    return "scheduled" if broadcast_approvals.exists?(status: "approved", schedule_state: "scheduled")

    "draft"
  end

  # A submission is distinct from any later delivery, bounce or complaint.
  def self.submission_status(approval, statuses, blocked: false)
    return "sending" unless approval.intent["marketing"]

    marketing_submission_status(approval.status, statuses, blocked:)
  end

  def self.marketing_submission_status(decision, statuses, blocked: false)
    if statuses.empty? || statuses.include?("claiming")
      return "sending" if decision == "approved" && !blocked
      return "stopped" unless statuses.include?("unknown")
    end
    return "awaiting_confirmation" if statuses.include?("unknown")
    return "completed_with_failures" if statuses.include?("failed")
    return "suppressed" if statuses == [ "suppressed" ]

    statuses.include?("suppressed") ? "partially_submitted" : "sent"
  end

  def add_recipient!(contact_id:, identity_id:, expected_address_version: nil)
    with_lock do
      raise InvalidRecipient, I18n.t("broadcast_error.started") if started?

      identity = workspace.contacts.find(contact_id).channel_identities.find_by!(id: identity_id, channel_type: channel_type)
      if !expected_address_version.nil? && identity.address_version.to_s != expected_address_version.to_s
        raise AddressChanged, I18n.t("broadcast_error.changed")
      end
      unless identity.recipient_status(topic: topic, version: identity.address_version) == :permission_recorded
        raise InvalidRecipient, I18n.t("broadcast_error.no_permission")
      end

      recipient = broadcast_recipients.find_or_initialize_by(contact_id: contact_id)
      if recipient.persisted?
        unless recipient.channel_identity_id == identity.id && recipient.address_version == identity.address_version
          raise InvalidRecipient, I18n.t("broadcast_error.already_selected")
        end
      else
        supersede_approvals
        recipient.update!(workspace_id: workspace_id, channel_identity_id: identity.id, address_version: identity.address_version)
      end
      recipient
    end
  end

  private

  def check_message_templates
    %i[subject body_markdown].each do |field|
      next if errors[field].present?
      begin
        Broadcasts::ContactText.new(self[field])
      rescue Broadcasts::ContactText::Invalid => error
        errors.add(field, error.message)
      end
    end
  end

  def preserve_started_content
    if (changes.keys & CONTENT_FIELDS).any? && started?
      errors.add(:base, I18n.t("broadcast_error.started"))
    end
  end

  def supersede_approvals
    broadcast_approvals.current.update_all(status: "superseded", updated_at: Time.current)
  end
end
