class SequenceEnrollment < ApplicationRecord
  belongs_to :sequence
  belongs_to :sequence_version
  has_many :deliveries
  belongs_to :current_step, class_name: "SequenceStep", optional: true
  belongs_to :source_delivery, class_name: "Delivery", optional: true
  belongs_to :source_attempt, class_name: "DeliveryAttempt", optional: true
  attr_readonly :workspace_id, :sequence_id, :sequence_version_id, :source_delivery_id, :source_attempt_id,
    :notification_id, :occurred_at, :period_start, :contact_id, :channel_identity_id, :address_version
  scope :open_records, -> { where(status: %w[running paused]) }

  def self.suppress!(workspace_id, digest, contact_id: nil, topic: TopicUnsubscribe::ALL_TOPICS)
    entries = open_records.where(workspace_id: workspace_id)
    matching = entries.where(source_attempt_id: DeliveryAttempt.where(address_digest: digest).select(:id))
    identities = ChannelIdentity.where(workspace_id: workspace_id, channel_type: "email", address_digest: digest)
    matching = matching.or(entries.where(source_attempt_id: nil, channel_identity_id: identities.select(:id)))
    matching = matching.or(entries.where(contact_id: contact_id)) if contact_id
    unless topic == TopicUnsubscribe::ALL_TOPICS
      matching = matching.where(sequence_version_id: SequenceStep.where(topic: topic).select(:sequence_version_id))
    end
    matching.update_all(status: "stopped", reason: "suppressed", updated_at: Time.current)
  end

  def identity
    ChannelIdentity.find_by(workspace_id: workspace_id, contact_id: contact_id, id: channel_identity_id, channel_type: "email")
  end

  def source_digest
    key = sequence_version.connector_source
    return source_attempt&.address_digest unless key
    return if source_attempt_id || source_delivery_id

    event = RelayMill::Connectors::Orders.event(workspace_id, key, notification_id)
    return unless event && event.topic == sequence_version.source_topic && event.revision == sequence_version.intent["source_revision"] &&
      event.contact_id == contact_id && event.channel_identity_id == channel_identity_id &&
      event.address_version == address_version && event.occurred_at == occurred_at

    event.address_digest
  end

  def eligibility(at_event: false)
    target = identity
    return "identity_removed" unless target
    digest = source_digest
    return "unverified_enrollment" unless digest
    return "address_changed" unless target.address_version == address_version && target.address_digest == digest

    topics = sequence_version.steps.map(&:topic).uniq
    topics.each do |topic|
      state = target.recipient_status(topic: topic, version: address_version)
      return state.to_s unless state == :permission_recorded

      if at_event
        grant = target.marketing_permissions.find_by!(topic: topic, address_version: address_version)
        return "permission_unproven" if [ grant.created_at, grant.granted_at, target.updated_at ].max >= occurred_at
      end
    end
    predicate = sequence_version.intent["segment"]
    if predicate
      # The current channel list cannot prove historical active-channel filters
      # after a separate identity is removed. Hold those predicates for review.
      if at_event && (target.contact.updated_at >= occurred_at || channel_rule?(predicate))
        return "audience_unproven"
      end
      times = at_event ? [ occurred_at, Time.current ] : [ Time.current ]
      times.each do |time|
        members = Segments::PredicateCompiler.new(predicate, now: time).matches(sequence.workspace)
        return "outside_segment" unless members.exists?(id: contact_id)
      end
    end
    nil
  end

  def channel_rule?(node)
    node["rules"] ? node["rules"].any? { |child| channel_rule?(child) } : node.fetch("field").start_with?("channel.")
  end

  def deadline_reached?(now)
    current_step.expires_minutes && now >= occurred_at + current_step.expires_minutes.minutes
  end

  def stop!(why)
    update!(status: "stopped", reason: why) if %w[running paused].include?(status)
  end

  def change!(user, operation)
    sequence.with_lock do
      raise BroadcastApproval::Forbidden unless sequence.workspace.memberships.exists?(user: user, role: %w[admin editor])
      reload
      return :conflict unless %w[running paused].include?(status)

      case operation
      when "exit"
        update!(status: "stopped", reason: "manual_exit", changed_by_id: user.id)
      when "pause"
        return :conflict unless status == "running"
        update!(status: "paused", reason: "manual_pause", changed_by_id: user.id)
      when "resume"
        return :conflict unless status == "paused"
        if (why = sequence_version.invalid_reason(Time.current) || eligibility || ("step_expired" if deadline_reached?(Time.current)))
          stop!(why)
          return :conflict
        end
        update!(status: "running", reason: nil, changed_by_id: user.id)
      else
        return :conflict
      end
      :ok
    end
  end
end
