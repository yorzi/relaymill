module Sequences
  # Called by authenticated receipt processing. Order jobs supply only a
  # reference and must recover the verified event from the mounted adapter.
  class Enroll
    def self.from_receipt(receipt, timestamp)
      attempt = receipt.delivery_attempt
      source = attempt.delivery
      return unless receipt.event == "delivered" && source.broadcast_id && source.marketing?
      return unless source.broadcast_approval.sender["provider"] == "aws_ses"

      SequenceVersion.where(workspace_id: source.workspace_id, source_account_id: source.channel_account_id,
        source_topic: source.broadcast_approval.intent.fetch("topic"), status: "approved").find_each do |version|
        next unless version.intent["source_arn"] == attempt.topic_arn

        new(version, attempt, receipt.notification_id, timestamp).record
      end
    end

    def self.from_order(workspace_id:, key:, reference:)
      return if Broadcasts.dispatch_paused?

      event = RelayMill::Connectors::Orders.event(workspace_id, key, reference)
      return unless event

      SequenceVersion.where(workspace_id:, connector_source: key, source_topic: event.topic, status: "approved").find_each do |version|
        new(version, nil, reference, nil, order: event).record
      end
    end

    def initialize(version, attempt, notification_id, timestamp, order: nil)
      @version = version
      @sequence = version.sequence
      @order = order
      @source = order || attempt.delivery
      @attempt = attempt
      @event = notification_id
      @timestamp = timestamp
    end

    def record
      @sequence.with_lock do
        @version.reload
        return unless @version.workspace_id == @source.workspace_id
        if @order
          return unless @version.connector_source == @order.key && @version.source_topic == @order.topic &&
            @version.intent["source_revision"] == @order.revision
          existing = @sequence.enrollments.find_by(source_delivery_id: nil, notification_id: @event)
        else
          return unless @version.source_account_id == @source.channel_account_id && @source.broadcast_id &&
            @version.source_topic == @source.broadcast_approval.intent.fetch("topic")
          existing = @sequence.enrollments.find_by(source_delivery_id: @source.id)
        end
        return existing if existing

        now = Time.current
        @sequence.roll!(now)
        entry = @sequence.enrollments.new(workspace_id: @source.workspace_id, sequence_version: @version,
          source_delivery: @attempt&.delivery, source_attempt: @attempt, notification_id: @event, occurred_at: occurred_at,
          contact_id: @source.contact_id, channel_identity_id: @source.channel_identity_id, address_version: @source.address_version)
        reason = rejection(entry, now)
        if reason
          state = %w[suppressed unsubscribed no_permission].include?(reason) ? "suppressed" : "held"
          entry.update!(status: state, reason: reason)
        else
          first = @version.steps.first
          entry.update!(period_start: @sequence.period_start, current_step: first, status: "running",
            due_at: entry.occurred_at + first.offset_minutes.minutes)
        end
        entry
      end
    end

    private

    def occurred_at
      return @order.occurred_at if @order
      return unless @timestamp.is_a?(String) && @timestamp.match?(/\A\d{4}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,9})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/)
      return unless Date.valid_date?(*@timestamp[0, 10].split("-").map(&:to_i))
      Time.iso8601(@timestamp).utc
    rescue ArgumentError
      nil
    end

    def rejection(entry, now)
      return "dispatch_paused" if Broadcasts.dispatch_paused?
      reason = @version.invalid_reason(now)
      return reason if reason
      time = entry.occurred_at
      return "time_unproven" unless time && time <= now && (@order || time >= @attempt.started_at)
      return "before_approval" if time < @version.effective_at
      return "order_unproven" if time == @version.effective_at
      return "past_period" if time < @sequence.period_start
      deadline = @version.steps.first.expires_minutes
      return "step_expired" if deadline && now >= time + deadline.minutes
      if (why = entry.eligibility(at_event: true))
        return why
      end

      contact = @sequence.enrollments.where(contact_id: entry.contact_id)
      return "already_active" if contact.open_records.exists?
      return "already_enrolled" if contact.exists?(sequence_version: @version, period_start: @sequence.period_start)
      "limit_reached" if @sequence.used >= @sequence.period_limit
    end
  end
end
