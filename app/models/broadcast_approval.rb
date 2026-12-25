class BroadcastApproval < ApplicationRecord
  include Broadcasts::ApprovalDecision

  class InvalidSubmission < StandardError; end
  class InvalidSubject < InvalidSubmission
    attr_reader :contact_id

    def initialize(contact_id)
      @contact_id = contact_id
      super(I18n.t("broadcast_error.invalid_subject"))
    end
  end
  class ReviewChanged < InvalidSubmission; end
  class Forbidden < StandardError; end

  belongs_to :broadcast
  belongs_to :submitted_by, class_name: "User"
  belongs_to :decided_by, class_name: "User", optional: true
  belongs_to :revoked_by, class_name: "User", optional: true
  attr_readonly :broadcast_id, :submitted_by_id, :snapshot, :recipient_input_digests, :intent, :intent_digest, :sender
  scope :current, -> { where(status: %w[pending approved]) }
  after_create_commit -> { RelayMill::Reviews.requested(:broadcast, id) }, if: -> { status == "pending" }

  scope :due, ->(now) {
    where(status: "approved", schedule_state: "scheduled", broadcast_id: Broadcast.where(scheduled_at: ..now).select(:id))
  }

  # A decision can be withdrawn after every message was already accepted.
  # Show only the latest review, with either a stopped schedule or an
  # outstanding, failed or skipped recipient on that exact dispatch.
  def self.inactive_schedules(workspace_id, separate: RelayMill::Reviews.separate_reviewer?(workspace_id))
    latest = joins(:broadcast).where(broadcasts: { workspace_id: workspace_id }).where(<<~SQL)
      NOT EXISTS (SELECT 1 FROM broadcast_approvals newer
        WHERE newer.broadcast_id = broadcast_approvals.broadcast_id AND newer.id > broadcast_approvals.id)
    SQL
    inactive = latest.where(status: %w[revoked superseded])
    if separate
      # SQL counterpart of missing_independent_review? for counts and pagination.
      blocked = latest.where(status: "approved").where(<<~SQL)
        broadcast_approvals.decided_at IS NULL OR broadcast_approvals.decided_by_id IS NULL
        OR broadcast_approvals.decided_by_id = broadcast_approvals.submitted_by_id
      SQL
      inactive = inactive.or(blocked)
    end

    unfinished = Delivery.where(workspace_id: workspace_id, marketing: true, status: %w[claiming unknown failed suppressed])
      .where("deliveries.broadcast_id = broadcast_approvals.broadcast_id AND deliveries.broadcast_approval_id = broadcast_approvals.id")
    inactive.where(schedule_state: "scheduled").or(inactive.where(schedule_state: "sending").where(unfinished.arel.exists))
  end

  def self.submit!(broadcast, user)
    with_review(broadcast, user) do |request|
      yield request if block_given?
      active = broadcast.broadcast_approvals.current.first
      if active && active.intent_digest == request.intent_digest && active.sender == request.sender
        # An earlier decision stays on record until explicitly withdrawn.
        raise InvalidSubmission, I18n.t("review_policy.previous") if active.requires_new_decision?

        next active
      end

      active&.update!(status: "superseded")
      request.save!
      request
    end
  end

  # Rendering a whole personalized letter can outlast SQLite's busy timeout.
  # Use a separate draft instance and no query cache. Only the new request
  # rebuilt under the lock may be shown or saved, and only for the same inputs.
  def self.with_review(broadcast, user)
    uncached do
      rendered = prepare(Broadcast.find(broadcast.id), user, render: true)
      broadcast.with_lock do
        current = prepare(broadcast, user, render: false)
        unless current.intent_digest == rendered.intent_digest && current.sender == rendered.sender
          raise ReviewChanged, I18n.t("broadcast_error.review_changed")
        end
        yield current
      end
    end
  end

  def self.prepare(broadcast, user, render:)
    role = broadcast.workspace.memberships.where(user: user).pick(:role)
    raise Forbidden unless %w[admin editor].include?(role)
    unless broadcast.subject.present? && broadcast.body_markdown.present? && broadcast.channel_account
      raise InvalidSubmission, I18n.t("broadcast_error.required")
    end

    raise InvalidSubmission, I18n.t("channel_tests.select_campaign_sender") if broadcast.channel_account.diagnostic_only?
    raise InvalidSubmission, I18n.t("broadcast_error.started") if broadcast.started?

    snapshot = Broadcasts::Audience.new(broadcast).snapshot
    validate = lambda do |message, contact_id = nil|
      error = message.content_error
      if error == :invalid_subject && contact_id && !broadcast.subject.match?(/[[:cntrl:]]/)
        raise InvalidSubject.new(contact_id)
      end
      raise InvalidSubmission, I18n.t("broadcast_error.#{error}") if error
    end
    inputs = Broadcasts::Intent.input_digests(broadcast, snapshot, &(validate if render))
    audience = Broadcasts::Intent::AudienceDigests.build(snapshot, inputs)
    intent = Broadcasts::Intent.fields(broadcast, audience)
    digest = Broadcasts::Intent.digest(intent)
    sender = broadcast.channel_account.sender_snapshot
    new(broadcast: broadcast, submitted_by: user, intent: intent, snapshot: snapshot, recipient_input_digests: inputs,
      sender: sender, intent_digest: digest)
  rescue Broadcasts::ContactText::Invalid => error
    raise InvalidSubmission, error.message
  end

  private_class_method :prepare

  def delivery_rows
    # A prior suppression is final for this broadcast/contact/channel, including after resubmission.
    broadcast.deliveries.where(workspace_id: broadcast.workspace_id, contact_id: snapshot.map(&:first), broadcast_approval_id: ..id)
  end

  # Use the submitted content only while the sender, audience, template and
  # personalization fingerprints still match. Never substitute a new address.
  def pending_message
    return unless status == "pending"

    self.class.transaction do
      next :changed unless matches_draft?

      contact_id, identity_id, version = snapshot.first
      identity = BroadcastRecipient.frozen_identity(broadcast, contact_id, identity_id)
      next unless identity&.recipient_status(topic: broadcast.topic, version: version.to_i) == :permission_recorded

      Broadcasts::EmailMessage.render(broadcast, identity)
    end
  rescue Broadcasts::ContactText::Invalid
    :changed
  end

  def missing_independent_review?
    status == "approved" && (!decided_by_id || !decided_at || submitted_by_id == decided_by_id)
  end

  def requires_new_decision?
    missing_independent_review? && RelayMill::Reviews.separate_reviewer?(broadcast.workspace_id)
  end

  # Display only. Read one rule for the page, never cache it for a decision.
  def self.review_warnings(approvals, workspace_id, separate: nil)
    missing = approvals.filter_map { |approval| approval.id if approval.missing_independent_review? }
    return Set.new if missing.empty?

    separate = RelayMill::Reviews.separate_reviewer?(workspace_id) if separate.nil?
    separate ? missing.to_set : Set.new
  end

  def check_frozen_recipients!(only_contact_id: nil, audience_cache: nil)
    broadcast.with_lock do
      reload
      return unless status == "approved" && !requires_new_decision?
      started = attempted?
      audience = matching_audience(started, audience_cache)
      unless audience
        update!(status: "superseded")
        return
      end

      rows = audience.snapshot
      rows = rows.select { |row| row.first.to_i == only_contact_id } if only_contact_id
      Broadcasts::FrozenRecipients.new(broadcast).check(rows, remaining_inputs: (audience.inputs if started))
    end
  end

  # Read-only freshness check. Extensions need no recipient preview or decision.
  def matches_draft?(audience_cache: nil)
    !matching_input_digests(audience_cache: audience_cache).nil?
  end

  # A fixed message has an empty map. A stale approval has no usable map.
  def matching_input_digests(audience_cache: nil)
    matching_audience(attempted?, audience_cache)&.inputs
  end

  private

  # The due scan only creates local rows. Even an unknown attempt counts,
  # but a rolled-back attempt must leave the full review in force.
  def attempted?
    schedule_state == "sending" && broadcast.deliveries.joins(:delivery_attempts)
      .exists?(workspace_id: broadcast.workspace_id, broadcast_approval_id: id, marketing: true)
  end

  def matching_audience(started, audience_cache)
    return unless broadcast.channel_account&.sender_snapshot == sender

    # The first durable claim always needs a fresh full review.
    audience = if started && audience_cache
      audience_cache.fetch(self)
    else
      Broadcasts::Intent::AudienceDigests.build(snapshot, recipient_input_digests)
    end
    return unless Broadcasts::Intent.fields(broadcast, audience) == intent && Broadcasts::Intent.digest(intent) == intent_digest
    return audience if started

    return unless Broadcasts::Intent.input_digests(broadcast, snapshot, previous: recipient_input_digests) == recipient_input_digests
    audience if audience_still_current?
  rescue Broadcasts::ContactText::Invalid, InvalidSubmission
    nil
  end

  def audience_still_current?
    unless (segment = broadcast.segment)
      rows = broadcast.broadcast_recipients.order(:contact_id).pluck(:contact_id, :channel_identity_id, :address_version)
      return rows.map { |row| row.map(&:to_s) } == snapshot
    end

    members = Segments::PredicateCompiler.new(segment.predicate).matches(broadcast.workspace).pluck(:id).to_set
    frozen_ids = snapshot.map { |row| row.first.to_i }.to_set
    return false unless members.subset?(frozen_ids)

    # A later consent withdrawal can remove members from an active-channel segment.
    # Only eligibility loss may shrink an existing approval without changing its intent.
    missing = snapshot.reject { |row| members.include?(row.first.to_i) }
    return true if missing.empty?

    Broadcasts::FrozenRecipients.new(broadcast).check(missing).none? { |row| row[:status] == :permission_recorded }
  end
end
