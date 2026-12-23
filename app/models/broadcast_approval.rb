class BroadcastApproval < ApplicationRecord
  include Broadcasts::ApprovalDecision

  class InvalidSubmission < StandardError; end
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

  def self.submit!(broadcast, user)
    broadcast.with_lock do
      request = prepare(broadcast, user)
      yield request if block_given?
      active = broadcast.broadcast_approvals.current.first
      return active if active && active.intent_digest == request.intent_digest && active.sender == request.sender

      active&.update!(status: "superseded")
      request.save!
      request
    end
  end

  # A preview never persists or supersedes a request. Callers hold the
  # broadcast lock and rebuild the full intent before any later submission.
  def self.prepare(broadcast, user)
    role = broadcast.workspace.memberships.where(user: user).pick(:role)
    raise Forbidden unless %w[admin editor].include?(role)
    unless broadcast.subject.present? && broadcast.body_markdown.present? && broadcast.channel_account
      raise InvalidSubmission, I18n.t("broadcast_error.required")
    end

    raise InvalidSubmission, I18n.t("channel_tests.select_campaign_sender") if broadcast.channel_account.diagnostic_only?
    raise InvalidSubmission, I18n.t("broadcast_error.started") if broadcast.started?

    snapshot = Broadcasts::Audience.new(broadcast).snapshot
    inputs = Broadcasts::Intent.input_digests(broadcast, snapshot) do |message|
      error = message.content_error
      raise InvalidSubmission, I18n.t("broadcast_error.#{error}") if error
    end
    intent = Broadcasts::Intent.fields(broadcast, snapshot, inputs)
    digest = Broadcasts::Intent.digest(intent)
    sender = broadcast.channel_account.sender_snapshot
    new(broadcast: broadcast, submitted_by: user, intent: intent, snapshot: snapshot, recipient_input_digests: inputs,
      sender: sender, intent_digest: digest)
  rescue Broadcasts::ContactText::Invalid => error
    raise InvalidSubmission, error.message
  end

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

  def check_frozen_recipients!(only_contact_id: nil)
    broadcast.with_lock do
      reload
      return unless status == "approved"
      started = attempted?
      unless intent_current?(started)
        update!(status: "superseded")
        return
      end

      snapshot.filter_map do |contact_id, identity_id, version|
        next if only_contact_id && contact_id.to_i != only_contact_id

        status = frozen_status(contact_id, identity_id, version)
        if started && status == :permission_recorded
          status = remaining_status(contact_id, identity_id, version)
        end
        { contact_id: contact_id, identity_id: identity_id, version: version, status: status }
      end
    end
  end

  # Read-only freshness check. Extensions need no recipient preview or decision.
  def matches_draft?
    intent_current?(attempted?)
  end

  private

  # The due scan only creates local rows. Even an unknown attempt counts,
  # but a rolled-back attempt must leave the full review in force.
  def attempted?
    schedule_state == "sending" && broadcast.deliveries.joins(:delivery_attempts)
      .exists?(workspace_id: broadcast.workspace_id, broadcast_approval_id: id, marketing: true)
  end

  def intent_current?(started)
    return false unless broadcast.channel_account&.sender_snapshot == sender &&
      Broadcasts::Intent.fields(broadcast, snapshot, recipient_input_digests) == intent &&
      Broadcasts::Intent.digest(intent) == intent_digest
    return true if started

    Broadcasts::Intent.input_digests(broadcast, snapshot, previous: recipient_input_digests) == recipient_input_digests &&
      audience_still_current?
  rescue Broadcasts::ContactText::Invalid, InvalidSubmission
    false
  end

  # Once an attempt exists, the snapshot is a ceiling. A new match cannot
  # join it and a change to one eligible reader cannot stop another reader.
  def remaining_status(contact_id, identity_id, version)
    if (segment = broadcast.segment)
      members = Segments::PredicateCompiler.new(segment.predicate).matches(broadcast.workspace)
      return :outside_segment unless members.exists?(id: contact_id)
    end
    unless recipient_input_digests.empty?
      current = Broadcasts::Intent.input_digests(broadcast, [ [ contact_id, identity_id, version ] ])
      return :personalization_changed unless current[contact_id] == recipient_input_digests.fetch(contact_id)
    end
    :permission_recorded
  rescue Broadcasts::ContactText::Invalid
    :personalization_changed
  end

  def frozen_status(contact_id, identity_id, version)
    identity = BroadcastRecipient.frozen_identity(broadcast, contact_id, identity_id)
    identity&.recipient_status(topic: broadcast.topic, version: version.to_i) || :identity_removed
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
    snapshot.all? do |contact_id, identity_id, version|
      next true if members.include?(contact_id.to_i)
      frozen_status(contact_id, identity_id, version) != :permission_recorded
    end
  end
end
