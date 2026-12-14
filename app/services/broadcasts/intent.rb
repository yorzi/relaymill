module Broadcasts
  class Intent
    def self.digest(value)
      check_numbers!(value)
      Digest::SHA256.hexdigest(JSON.generate(value, rfc8785: true))
    end

    # JCS uses IEEE-754 numbers. Two different SQLite integer filters must never share an approval digest.
    def self.check_numbers!(value)
      case value
      when Hash then value.each_value { |item| check_numbers!(item) }
      when Array then value.each { |item| check_numbers!(item) }
      when Integer
        raise BroadcastApproval::InvalidSubmission, "Use text for large integer identifiers in an approval predicate." if value.abs > (2**53 - 1)
      end
    end
    private_class_method :check_numbers!

    def self.input_digests(broadcast, snapshot, previous: nil)
      fields = [ broadcast.subject, broadcast.body_markdown ].flat_map { |source| ContactText.new(source).fields }.uniq
      return {} if fields.empty?

      contact_fields = fields - [ "email" ]
      include_email = fields.include?("email")
      scope = ChannelIdentity.where(workspace_id: broadcast.workspace_id, channel_type: broadcast.channel_type)
      scope = scope.preload(:contact) if contact_fields.any?
      inputs = {}
      snapshot.each_slice(500) do |rows|
        identities = scope.where(id: rows.map(&:second)).index_by { |identity| [ identity.contact_id.to_s, identity.id.to_s ] }
        rows.each do |contact_id, identity_id, version|
          identity = identities[[ contact_id, identity_id ]]
          original = previous&.[](contact_id)
          inputs[contact_id] = fingerprint(identity, contact_fields, include_email, original) do
            identity&.recipient_status(topic: broadcast.topic, version: version.to_i) != :permission_recorded
          end
        end
      end
      inputs
    end

    # Recheck eligibility here only for changed or missing inputs. A blocked
    # reader retains the approved digest. A claim separately checks consent
    # even when the personalized inputs still match.
    def self.fingerprint(identity, contact_fields, include_email, original, &blocked)
      raise ContactText::Invalid, "The selected identity is unavailable." unless identity

      values = ContactText.values_for(identity, contact_fields)
      values["email_digest"] = identity.address_digest if include_email
      current = digest(values)
      return original if original && current != original && blocked.call

      current
    rescue ContactText::Invalid
      raise unless original && blocked.call

      original
    end
    private_class_method :fingerprint

    def self.fields(broadcast, snapshot, input_digests)
      fields = {
        "workspace_id" => broadcast.workspace_id.to_s, "broadcast_id" => broadcast.id.to_s,
        "channel_account_id" => broadcast.channel_account_id&.to_s, "channel_type" => broadcast.channel_type,
        "topic" => broadcast.topic, "subject" => broadcast.subject, "body_markdown" => broadcast.body_markdown,
        "template_id" => ("studio_letter" if broadcast.email_format == "studio_letter"),
        "template_revision_digest" => (StudioLetter::REVISION if broadcast.email_format == "studio_letter"),
        "rendered_inputs_digest" => digest(input_digests),
        "segment_id" => broadcast.segment_id&.to_s, "segment_predicate_json" => broadcast.segment&.predicate,
        "recipient_snapshot_digest" => digest(snapshot), "target_kind" => "contact",
        "channel_destination_snapshot_digest" => nil, "scheduled_at_iso8601" => broadcast.scheduled_at&.utc&.iso8601(6)
      }
      profile = MarketingProfile.for(broadcast.channel_account)
      fields["marketing"] = profile if profile
      fields
    end
  end
end
