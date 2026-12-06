module Broadcasts
  class Audience
    def initialize(broadcast)
      @broadcast = broadcast
    end

    def snapshot
      explicit = @broadcast.broadcast_recipients.index_by(&:contact_id)
      rows = if (segment = @broadcast.segment)
        contacts = Segments::PredicateCompiler.new(segment.predicate).matches(@broadcast.workspace)
        contacts.find_each.map do |contact|
          selected = explicit[contact.id]
          selected ? explicit_row(selected) : choose(contact)
        end
      else
        explicit.values.map { |selected| explicit_row(selected) }
      end
      raise Broadcast::InvalidRecipient, "Select at least one eligible recipient." if rows.empty?

      rows.sort.map { |row| row.map(&:to_s) }
    end

    private

    def explicit_row(selected)
      unless selected.review.status == :permission_recorded
        raise Broadcast::InvalidRecipient, "Contact ##{selected.contact_id}: the selected address is unavailable."
      end
      [ selected.contact_id, selected.channel_identity_id, selected.address_version ]
    end

    def choose(contact)
      candidates = contact.channel_identities.where(channel_type: @broadcast.channel_type).select do |identity|
        identity.recipient_status(topic: @broadcast.topic, version: identity.address_version) == :permission_recorded
      end
      if candidates.empty?
        raise Broadcast::InvalidRecipient, "Contact ##{contact.id}: no eligible address for this topic."
      end
      selected = candidates.one? ? candidates.first : candidates.find { |identity| identity.address == contact.email }
      raise Broadcast::InvalidRecipient, "Contact ##{contact.id}: select an email identity." unless selected
      [ contact.id, selected.id, selected.address_version ]
    end
  end
end
