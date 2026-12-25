# frozen_string_literal: true

module Broadcasts
  # Read committed state on the sending side of the claim. A late withdrawal
  # can stop the handoff, but cannot make a durable attempt available again.
  class MarketingHandoff
    def self.allowed?(attempt, account, consent, audience_cache: nil)
      Delivery.uncached { new(attempt, account, consent, audience_cache).confirmed? }
    end

    def initialize(attempt, account, consent, audience_cache)
      @audience_cache = audience_cache
      @attempt, @account, @consent = attempt, account, consent
    end

    def confirmed?
      # Sequence eligibility can stop an enrollment and needs a writer.
      return Delivery.transaction { allowed? } unless @attempt.delivery.broadcast_id

      # Compare SQLite's commit counter on the same connection, outside the
      # read snapshot. A concurrent writer may have withdrawn this grant.
      # Reread once with the writer lock in that case, never in a retry loop.
      Delivery.with_connection do |db|
        version = db.select_value("PRAGMA data_version")
        next false unless Delivery.transaction(joinable: false) { allowed? }
        next true if version && db.select_value("PRAGMA data_version") == version

        Delivery.transaction { allowed? }
      end
    end

    private

    def allowed?
      @delivery = Delivery.find_by(id: @attempt.delivery_id)
      return false unless @delivery&.marketing? && @delivery.status == "unknown" && @delivery.channel_account_id == @account.id
      current = @delivery.delivery_attempt
      return false unless current == @attempt && current.outcome == "unknown" && !current.responded_at && !current.unsubscribed_at
      return false unless ChannelAccount.exists?(workspace_id: @delivery.workspace_id, id: @account.id, updated_at: @account.updated_at)
      if current.retry_of_id
        member = Membership.find_by(workspace_id: @delivery.workspace_id, user_id: current.authorized_by_id)
        return false unless member&.can_retry_delivery?
      end
      return false if @consent && !TrackingConsent.active_at(Time.current).exists?(@consent.id)

      @delivery.broadcast_id ? broadcast_allowed? : sequence_allowed?
    end

    def broadcast_allowed?
      approval = @delivery.broadcast_approval
      return false unless approval&.status == "approved" && approval.schedule_state == "sending" && !approval.requires_new_decision?
      broadcast = approval.broadcast
      return false unless broadcast.id == @delivery.broadcast_id && broadcast.scheduled_at && broadcast.scheduled_at <= Time.current
      return false unless approval.matches_draft?(audience_cache: @audience_cache)

      # Resolve this exact address version and its grant in one query. Never
      # substitute another address or enumerate the rest of the audience.
      identity = ChannelIdentity.joins(:marketing_permissions)
        .where(marketing_permissions: { topic: broadcast.topic, address_version: @delivery.address_version })
        .find_by(workspace_id: @delivery.workspace_id, contact_id: @delivery.contact_id, id: @delivery.channel_identity_id,
          channel_type: @delivery.channel_type, address_version: @delivery.address_version,
          address_digest: @attempt.address_digest, subscribed: true)
      return false unless identity && !identity.topic_opted_out?(broadcast.topic) && !AddressSuppression.for_identity(identity).exists?
      if (segment = broadcast.segment)
        members = Segments::PredicateCompiler.new(segment.predicate).matches(broadcast.workspace)
        return false unless members.exists?(id: identity.contact_id)
      end
      inputs = approval.recipient_input_digests
      inputs.empty? || Intent.input_matches?(identity, EmailMessage::Template.new(broadcast).fields, inputs[identity.contact_id.to_s])
    end

    def sequence_allowed?
      entry = @delivery.sequence_enrollment
      now = Time.current
      entry&.status == "running" && entry.current_step_id == @delivery.sequence_step_id &&
        entry.sequence_version_id == @delivery.sequence_version_id && entry.due_at <= now &&
        Sequences::Progress.new(entry).eligible?(now)
    end
  end
end
