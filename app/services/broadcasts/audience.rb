module Broadcasts
  class Audience
    Review = Data.define(:count, :eligible, :issues, :examples) do
      def ready?
        count.positive? && count == eligible
      end
    end

    def initialize(broadcast)
      @broadcast = broadcast
    end

    # Read all batches at the same point in time, retaining at most ten
    # examples. Never reuse a preview as the approval snapshot.
    def segment_review
      count = eligible = 0
      issues = Hash.new(0)
      examples = []
      Contact.transaction(joinable: false) do
        each_segment_member do |contact, identity, reason|
          count += 1
          if identity
            eligible += 1
          else
            issues[reason] += 1
            examples << [ contact.id, contact.display_name, reason ] if examples.size < 10
          end
        end
      end
      Review.new(count, eligible, issues, examples)
    end

    def snapshot
      rows = []
      if @broadcast.segment
        each_segment_member do |contact, identity, reason|
          unless identity
            key = reason == :ambiguous ? "broadcast_error.ambiguous" : "broadcast_error.ineligible"
            raise Broadcast::InvalidRecipient, I18n.t(key, id: contact.id)
          end
          rows << [ contact.id, identity.id, identity.address_version ]
        end
      else
        rows = @broadcast.broadcast_recipients.pluck(:contact_id, :channel_identity_id, :address_version)
        blocked = FrozenRecipients.new(@broadcast).check(rows).find { |row| row[:status] != :permission_recorded }
        raise Broadcast::InvalidRecipient, I18n.t("broadcast_error.unavailable", id: blocked[:contact_id]) if blocked
      end
      raise Broadcast::InvalidRecipient, I18n.t("broadcast_error.empty") if rows.empty?

      rows.sort.map { |row| row.map(&:to_s) }
    end

    # The web preview may show the eligible subset even when another row
    # blocks submission. Never use it to approve, schedule or add an address.
    def preview_identity_ids
      dispatch = @broadcast.broadcast_approvals.find_by(schedule_state: "sending")
      return [] if dispatch && dispatch.status != "approved"

      if !dispatch && @broadcast.segment
        ids = []
        each_segment_member { |_, identity, _| ids << identity.id if identity }
        return ids
      end

      rows = dispatch&.snapshot || @broadcast.broadcast_recipients.order(:contact_id)
        .pluck(:contact_id, :channel_identity_id, :address_version)
      checker = FrozenRecipients.new(@broadcast)
      rows.each_slice(500).flat_map do |batch|
        checks = checker.check(batch, remaining_inputs: dispatch&.recipient_input_digests)
        checks.filter_map { |row| row[:identity_id].to_i if row[:status] == :permission_recorded }
      end
    end

    private

    def each_segment_member
      contacts = Segments::PredicateCompiler.new(@broadcast.segment.predicate).matches(@broadcast.workspace)
      contacts.select(:id, :name, :email).find_in_batches(batch_size: 500) do |batch|
        ids = batch.map(&:id)
        selections = @broadcast.broadcast_recipients.where(contact_id: ids).index_by(&:contact_id)
        identities = ChannelIdentity.where(workspace_id: @broadcast.workspace_id, contact_id: ids,
          channel_type: @broadcast.channel_type).order(:id).to_a
        by_contact = identities.group_by(&:contact_id)
        statuses = ChannelIdentity.recipient_statuses(identities, topic: @broadcast.topic)
        batch.each do |contact|
          choices = by_contact.fetch(contact.id, [])
          identity, reason = choose(contact, selections[contact.id], choices, statuses)
          yield contact, identity, reason
        end
      end
    end

    def choose(contact, selection, choices, statuses)
      if selection
        # A changed or removed selection must never fall back to another address.
        identity = choices.find { |candidate| candidate.id == selection.channel_identity_id }
        return [ nil, :identity_removed ] unless identity
        return [ nil, :address_changed ] unless identity.address_version == selection.address_version

        status = statuses.fetch(identity.id)
        return status == :permission_recorded ? [ identity, nil ] : [ nil, status ]
      end
      return [ nil, :no_address ] if choices.empty?

      candidates = choices.select { |identity| statuses.fetch(identity.id) == :permission_recorded }
      if candidates.empty?
        reasons = choices.map { |identity| statuses.fetch(identity.id) }
        return [ nil, %i[suppressed unsubscribed no_permission].find { |reason| reasons.include?(reason) } ]
      end
      return [ candidates.first, nil ] if candidates.one?

      primary = candidates.find { |identity| identity.address == contact.email }
      primary ? [ primary, nil ] : [ nil, :ambiguous ]
    end
  end
end
