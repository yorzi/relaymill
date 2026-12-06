class BroadcastApproval < ApplicationRecord
  class InvalidSubmission < StandardError; end
  class Forbidden < StandardError; end

  belongs_to :broadcast
  belongs_to :submitted_by, class_name: "User"
  belongs_to :decided_by, class_name: "User", optional: true
  belongs_to :revoked_by, class_name: "User", optional: true
  attr_readonly :broadcast_id, :submitted_by_id, :snapshot, :intent, :intent_digest, :sender
  scope :current, -> { where(status: %w[pending approved]) }

  def self.submit!(broadcast, user)
    broadcast.with_lock do
      role = broadcast.workspace.memberships.where(user: user).pick(:role)
      raise Forbidden unless %w[admin editor].include?(role)
      unless broadcast.subject.present? && broadcast.body_markdown.present? && broadcast.channel_account
        raise InvalidSubmission, "Save a subject, message body and sender before submitting."
      end

      snapshot = Broadcasts::Audience.new(broadcast).snapshot
      intent = Broadcasts::Intent.fields(broadcast, snapshot)
      digest = Broadcasts::Intent.digest(intent)
      sender = broadcast.channel_account.slice(:provider, :region, :from_address)
      active = broadcast.broadcast_approvals.current.first
      return active if active && active.intent_digest == digest && active.sender == sender

      active&.update!(status: "superseded")
      broadcast.broadcast_approvals.create!(submitted_by: user, intent: intent, snapshot: snapshot, sender: sender, intent_digest: digest)
    end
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

  def check_frozen_recipients!
    broadcast.with_lock do
      reload
      return unless status == "approved"
      unless matches_draft?
        update!(status: "superseded")
        return
      end

      snapshot.map do |contact_id, identity_id, version|
        review = BroadcastRecipient.review_for(broadcast, contact_id, identity_id, version.to_i)
        { contact_id: contact_id, identity_id: identity_id, version: version, status: review.status }
      end
    end
  end

  private

  def matches_draft?
    broadcast.channel_account&.slice(:provider, :region, :from_address) == sender &&
      Broadcasts::Intent.fields(broadcast, snapshot) == intent && Broadcasts::Intent.digest(intent) == intent_digest && audience_still_current?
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
      identity = ChannelIdentity.find_by(id: identity_id, workspace_id: broadcast.workspace_id,
        contact_id: contact_id, channel_type: broadcast.channel_type)
      !identity || identity.recipient_status(topic: broadcast.topic, version: version.to_i) != :permission_recorded
    end
  end
end
