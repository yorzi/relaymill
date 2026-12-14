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
      Contact.transaction do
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
            message = reason == :ambiguous ? "select an email identity." : "no eligible address for this topic."
            raise Broadcast::InvalidRecipient, "Contact ##{contact.id}: #{message}"
          end
          rows << [ contact.id, identity.id, identity.address_version ]
        end
      else
        @broadcast.broadcast_recipients.each do |selected|
          unless selected.review.status == :permission_recorded
            raise Broadcast::InvalidRecipient, "Contact ##{selected.contact_id}: the selected address is unavailable."
          end
          rows << [ selected.contact_id, selected.channel_identity_id, selected.address_version ]
        end
      end
      raise Broadcast::InvalidRecipient, "Select at least one eligible recipient." if rows.empty?

      rows.sort.map { |row| row.map(&:to_s) }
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
