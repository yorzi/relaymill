class SequenceVersion < ApplicationRecord
  class Invalid < StandardError; end
  class Conflict < StandardError; end

  FIELDS = %w[source_account_id source_topic connector_source segment_id starts_at ends_at until_revoked period_hours period_limit expand_now].freeze
  belongs_to :sequence
  belongs_to :source_account, class_name: "ChannelAccount", optional: true
  belongs_to :segment, optional: true
  belongs_to :submitted_by, class_name: "User"
  has_many :steps, -> { order(:position) }, class_name: "SequenceStep", inverse_of: :sequence_version, dependent: :delete_all
  has_many :enrollments, class_name: "SequenceEnrollment"
  attr_readonly :workspace_id, :sequence_id, :revision, :intent, :intent_digest, :submitted_by_id, *FIELDS
  scope :current, -> { where(status: %w[pending approved]) }
  after_create_commit -> { RelayMill::Reviews.requested(:sequence, id) }, if: -> { status == "pending" }
  validates :source_topic, format: { with: MarketingPermission::TOPIC }
  validates :period_hours, numericality: { only_integer: true, in: 1..87600 }
  validates :period_limit, numericality: { only_integer: true, in: 1..2_147_483_647 }
  validates :starts_at, presence: true
  validate :valid_end, on: :create

  def self.submit!(sequence, user, attributes:, steps:, replaces: nil)
    sequence.with_lock do
      raise BroadcastApproval::Forbidden unless sequence.workspace.memberships.exists?(user: user, role: %w[admin editor])

      prior = sequence.versions.order(:revision).last
      raise Conflict unless prior&.id.to_s == replaces.to_s
      raise Invalid unless steps.is_a?(Array) && steps.any?

      version = sequence.versions.build(attributes.stringify_keys.slice(*FIELDS))
      version.connector_source = version.connector_source.presence
      if version.connector_source
        version.source_account_id = nil
        source = RelayMill::Connectors::Orders.find(sequence.workspace_id, version.connector_source)
        raise Invalid unless source
        version.source_topic = source.topic
      end
      version.assign_attributes(workspace_id: sequence.workspace_id, revision: prior&.revision.to_i + 1, submitted_by: user)
      version.validate!
      raise Invalid if version.segment_id && version.segment&.workspace_id != sequence.workspace_id
      steps.each_with_index do |fields, index|
        step = version.steps.build(fields.stringify_keys.slice(*SequenceStep::FIELDS))
        step.assign_attributes(workspace_id: sequence.workspace_id, sequence_id: sequence.id, position: index + 1)
        step.validate!
      end
      version.intent = version.live_intent
      version.intent_digest = Broadcasts::Intent.digest(version.intent)
      prior&.supersede!
      version.save!
      version
    end
  end

  def effective_at
    [ decided_at, starts_at ].max if decided_at
  end

  def live_intent
    raise Invalid if segment_id && segment&.workspace_id != workspace_id
    raise Invalid unless steps.any? && steps.each_with_index.all? { |step, i| step.position == i + 1 }
    raise Invalid unless steps.each_cons(2).all? { |a, b| a.offset_minutes <= b.offset_minutes }

    attributes.slice(*FIELDS, "sequence_id", "workspace_id", "revision").except("connector_source").merge(trigger_intent).merge(
      "starts_at" => starts_at.utc.iso8601(6), "ends_at" => ends_at&.utc&.iso8601(6),
      # Enrollment-only previews never authorized outbound messages.
      "dispatch" => "ordered_email/v1", "channel" => "email", "segment" => segment&.predicate,
      "exit" => "permission_identity_segment_or_manual", "renderer" => "contact-text/v1", "steps" => steps.map(&:snapshot))
  end

  def matches?
    intent_digest == Broadcasts::Intent.digest(intent) && intent_digest == Broadcasts::Intent.digest(live_intent)
  rescue Invalid, BroadcastApproval::InvalidSubmission, ActiveRecord::Encryption::Errors::Base
    false
  end

  def decide!(user, decision)
    raise Invalid unless %w[approved rejected revoked].include?(decision)

    sequence.with_lock do
      raise BroadcastApproval::Forbidden unless sequence.workspace.memberships.exists?(user: user, approver: true)
      reload
      return :ok if decision == status
      if decision == "revoked"
        return :conflict unless status == "approved"

        update!(status: "revoked", revoked_by_id: user.id, revoked_at: Time.current)
        stop_open!("revoked")
      else
        return :conflict unless status == "pending"
        if decision == "approved" && (!matches? || (ends_at && ends_at <= Time.current))
          supersede!
          return :conflict
        end
        update!(status: decision, decided_at: Time.current, decided_by_id: user.id)
        sequence.authorize_period!(self) if decision == "approved"
      end
      :ok
    end
  end

  def supersede!
    return unless %w[pending approved].include?(status)
    update!(status: "superseded")
    stop_open!("superseded")
  end

  def stop_open!(reason)
    enrollments.open_records.update_all(status: "stopped", reason: reason, updated_at: Time.current)
  end

  def invalid_reason(now)
    return status unless status == "approved"
    return "not_started" if now < effective_at
    return "expired" if ends_at && now >= ends_at
    "approval_changed" unless matches?
  end

  private

  def trigger_intent
    if connector_source
      source = RelayMill::Connectors::Orders.find(workspace_id, connector_source)
      raise Invalid unless source && source_account_id.nil? && source_topic == source.topic

      return { "trigger" => RelayMill::Connectors::Orders::TOPICS.fetch(source.topic),
        "source" => { "key" => source.key, "label" => source.label },
        "source_revision" => source.revision }
    end

    raise Invalid unless source_account&.provider == "aws_ses" && source_account.workspace_id == workspace_id
    profile = Broadcasts::MarketingProfile.for(source_account)
    raise Invalid unless profile

    { "trigger" => "ses.broadcast.delivered", "source" => source_account.sender_snapshot,
      "source_revision" => source_account.updated_at.utc.iso8601(6), "source_arn" => profile.fetch("topic_arn") }
  end

  def valid_end
    return if until_revoked? && ends_at.nil?
    return if !until_revoked? && starts_at && ends_at && ends_at > starts_at && ends_at > Time.current
    errors.add(:ends_at, :invalid)
  end
end
