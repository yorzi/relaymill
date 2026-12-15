class BroadcastApproval < ApplicationRecord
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
      role = broadcast.workspace.memberships.where(user: user).pick(:role)
      raise Forbidden unless %w[admin editor].include?(role)
      unless broadcast.subject.present? && broadcast.body_markdown.present? && broadcast.channel_account
        raise InvalidSubmission, "Save a subject, message body and sender before submitting."
      end

      raise InvalidSubmission, "This broadcast has started. Create a new draft." if broadcast.started?

      snapshot = Broadcasts::Audience.new(broadcast).snapshot
      inputs = Broadcasts::Intent.input_digests(broadcast, snapshot)
      intent = Broadcasts::Intent.fields(broadcast, snapshot, inputs)
      digest = Broadcasts::Intent.digest(intent)
      sender = broadcast.channel_account.sender_snapshot
      active = broadcast.broadcast_approvals.current.first
      return active if active && active.intent_digest == digest && active.sender == sender

      active&.update!(status: "superseded")
      broadcast.broadcast_approvals.create!(submitted_by: user, intent: intent, snapshot: snapshot, recipient_input_digests: inputs,
        sender: sender, intent_digest: digest)
    end
  rescue Broadcasts::ContactText::Invalid => error
    raise InvalidSubmission, error.message
  end

  def decide!(user, decision)
    raise ArgumentError unless %w[approved rejected].include?(decision)
    broadcast.with_lock do
      raise Forbidden unless broadcast.workspace.memberships.exists?(user: user, approver: true)
      reload
      return :conflict unless %w[pending approved].include?(status)
      unless matches_draft?
        update!(status: "superseded")
        return :conflict
      end
      return :ok if status == decision
      return :conflict unless status == "pending"

      update!(status: decision, decided_by: user, decided_at: Time.current)
      :ok
    end
  end

  def revoke!(user)
    broadcast.with_lock do
      raise Forbidden unless broadcast.workspace.memberships.exists?(user: user, approver: true)
      reload
      return :ok if status == "revoked"
      return :conflict unless status == "approved"

      update!(status: "revoked", revoked_by: user, revoked_at: Time.current)
      :ok
    end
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
      unless matches_draft?
        update!(status: "superseded")
        return
      end

      # A claim still validates the entire approval above. Only this recipient
      # needs a fresh delivery decision. Scheduling checks the whole audience.
      snapshot.filter_map do |contact_id, identity_id, version|
        next if only_contact_id && contact_id.to_i != only_contact_id

        { contact_id: contact_id, identity_id: identity_id, version: version, status: frozen_status(contact_id, identity_id, version) }
      end
    end
  end

  # Read-only freshness check. Extensions need no recipient preview or decision.
  def matches_draft?
    inputs = Broadcasts::Intent.input_digests(broadcast, snapshot, previous: recipient_input_digests)
    inputs == recipient_input_digests && broadcast.channel_account&.sender_snapshot == sender &&
      Broadcasts::Intent.fields(broadcast, snapshot, inputs) == intent && Broadcasts::Intent.digest(intent) == intent_digest && audience_still_current?
  rescue Broadcasts::ContactText::Invalid, InvalidSubmission
    false
  end

  private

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
