module Sequences
  class Progress
    # Run inside the transaction which records the provider evidence. A
    # paused reader can consume that evidence later on the next due scan.
    def self.reconcile!(delivery)
      return unless delivery.sequence_enrollment_id && !Broadcasts.dispatch_paused?

      entry = SequenceEnrollment.find(delivery.sequence_enrollment_id)
      entry.with_lock { new(entry).advance!(delivery) }
    end

    def initialize(entry)
      @entry = entry
      @version = entry.sequence_version
      @step = entry.current_step
    end

    def eligible?(now)
      reason = @version.invalid_reason(now) || @entry.eligibility
      reason ||= "step_expired" if @entry.deadline_reached?(now)
      reason ||= "unverified_enrollment" unless reason || original_event?
      reason ||= "step_mismatch" unless reason || original_step?
      @entry.stop!(reason) if reason
      reason.nil?
    end

    def advance!(delivery)
      return unless @entry.status == "running" && delivery.sequence_enrollment_id == @entry.id &&
        delivery.sequence_version_id == @version.id && delivery.sequence_step_id == @step.id
      return unless accepted?(delivery)

      now = Time.current
      return unless eligible?(now)

      following = @version.steps.find { |candidate| candidate.position == @step.position + 1 }
      if following.nil?
        @entry.update!(status: "completed", reason: nil)
      elsif following.expires_minutes && now >= @entry.occurred_at + following.expires_minutes.minutes
        @entry.stop!("step_expired")
      else
        @entry.update!(current_step: following, due_at: @entry.occurred_at + following.offset_minutes.minutes, reason: nil)
      end
    end

    private

    def original_event?
      if @version.connector_source
        return @entry.occurred_at > @version.effective_at && @entry.occurred_at >= @entry.period_start &&
          @entry.source_digest.present?
      end
      source = @entry.source_delivery
      attempt = @entry.source_attempt
      return false unless source && attempt
      source.broadcast_id && source.marketing? && source.workspace_id == @entry.workspace_id &&
        source.contact_id == @entry.contact_id && source.channel_identity_id == @entry.channel_identity_id &&
        source.address_version == @entry.address_version && source.channel_account_id == @version.source_account_id &&
        source.broadcast_approval.intent["topic"] == @version.source_topic && source.status == "delivered" &&
        attempt.delivery_id == source.id && attempt.topic_arn == @version.intent["source_arn"] &&
        attempt.delivery_receipts.exists?(event: "delivered", notification_id: @entry.notification_id) &&
        @entry.occurred_at > @version.effective_at && @entry.occurred_at >= @entry.period_start
    end

    def original_step?
      return false unless @entry.due_at == @entry.occurred_at + @step.offset_minutes.minutes
      return true if @step.position == 1

      previous = @version.steps.find { |candidate| candidate.position == @step.position - 1 }
      prior_delivery = @entry.deliveries.find_by(sequence_step: previous)
      prior_delivery && accepted?(prior_delivery)
    end

    def accepted?(delivery)
      return false unless %w[provider_accepted delivered].include?(delivery.status)

      delivery.delivery_attempts.any? do |attempt|
        next false unless attempt.address_digest == @entry.source_digest
        if attempt.topic_arn.empty?
          delivery.sender_snapshot["provider"] == "smtp" && attempt.outcome == "provider_accepted" && attempt.responded_at?
        else
          attempt.provider_message_id.present? && ((attempt.outcome == "provider_accepted" && attempt.responded_at?) ||
            attempt.delivery_receipts.exists?(event: %w[provider_accepted delivered]))
        end
      end
    end
  end
end
