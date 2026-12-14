module Sequences
  class Dispatch
    def self.call(entry, step_id:)
      Broadcasts::MarketingSubmission.submit { new(entry, step_id).claim }
    end

    def self.retry_failed(delivery, attempt_id:, user:)
      return unless delivery.sequence_enrollment_id

      Broadcasts::MarketingSubmission.submit do
        new(delivery.sequence_enrollment, delivery.sequence_step_id).claim(operator: user, attempt_id: attempt_id)
      end
    end

    def initialize(entry, step_id)
      @entry = entry
      @step_id = step_id
    end

    def claim(operator: nil, attempt_id: nil)
      return if Broadcasts.dispatch_paused?

      @entry.with_lock do
        authorize!(operator) if operator
        now = Time.current
        return unless @entry.status == "running" && @entry.current_step_id == @step_id && @entry.due_at <= now

        delivery = @entry.deliveries.find_by(sequence_step_id: @step_id)
        progress = Progress.new(@entry)
        if operator
          return unless delivery&.retryable? && delivery.delivery_attempt.id.to_s == attempt_id.to_s
          previous = delivery.delivery_attempt
          return unless previous.address_digest == @entry.source_attempt.address_digest
        elsif delivery
          progress.advance!(delivery)
          return
        end
        return unless progress.eligible?(now)
        step = @entry.current_step
        profile = @entry.sequence_version.intent.fetch("steps").fetch(step.position - 1).fetch("profile")
        delivery ||= @entry.deliveries.create!(workspace_id: @entry.workspace_id, sequence_version: @entry.sequence_version,
          sequence_step: step, channel_account_id: step.channel_account_id, channel_type: "email", marketing: true,
          contact_id: @entry.contact_id, channel_identity_id: @entry.channel_identity_id,
          address_version: @entry.address_version, status: "claiming")

        Broadcasts::MarketingSubmission.prepare(delivery, step, @entry.identity, profile, previous: previous, operator: operator)
      rescue Broadcasts::ContactText::Invalid
        delivery.update!(status: "failed") unless operator
        @entry.stop!("render_failed")
        nil
      end
    end

    private

    def authorize!(operator)
      member = Membership.find_by(workspace_id: @entry.workspace_id, user: operator)
      raise BroadcastApproval::Forbidden unless member&.can_retry_delivery?
    end
  end
end
