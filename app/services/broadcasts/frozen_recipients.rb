module Broadcasts
  # Fetch only the selected identities. Never follow a contact's new primary
  # address or carry an eligibility decision across schedule and claim locks.
  class FrozenRecipients
    def initialize(broadcast)
      @broadcast = broadcast
    end

    def check(rows, remaining_inputs: nil)
      fields = EmailMessage::Template.new(@broadcast).fields if remaining_inputs&.any?
      scope = ChannelIdentity.where(workspace_id: @broadcast.workspace_id, channel_type: @broadcast.channel_type)
      scope = scope.preload(:contact) if fields && (fields - [ "email" ]).any?
      if remaining_inputs && @broadcast.segment
        segment = Segments::PredicateCompiler.new(@broadcast.segment.predicate).matches(@broadcast.workspace)
      end

      rows.each_slice(500).flat_map do |batch|
        members = segment.where(id: batch.map(&:first)).pluck(:id).to_set if segment
        identities = scope.where(id: batch.map(&:second)).index_by(&:id)
        statuses = ChannelIdentity.recipient_statuses(identities.values, topic: @broadcast.topic)
        batch.map do |contact_id, identity_id, version|
          identity = identities[identity_id.to_i]
          status = if !identity || identity.contact_id != contact_id.to_i
            :identity_removed
          elsif identity.address_version != version.to_i
            :address_changed
          elsif statuses.fetch(identity.id) != :permission_recorded
            statuses.fetch(identity.id)
          elsif members && !members.include?(identity.contact_id)
            :outside_segment
          elsif fields && !Intent.input_matches?(identity, fields, remaining_inputs.fetch(contact_id))
            :personalization_changed
          else
            :permission_recorded
          end
          { contact_id: contact_id, identity_id: identity_id, version: version, status: status }
        end
      end
    end
  end
end
