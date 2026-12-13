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

      snapshot.to_h do |contact_id, identity_id, version|
        identity = BroadcastRecipient.frozen_identity(broadcast, contact_id, identity_id)
        fingerprint = if previous && identity&.recipient_status(topic: broadcast.topic, version: version.to_i) != :permission_recorded
          # Withdrawal keeps the approved inputs for this blocked recipient.
          previous[contact_id]
        else
          values = ContactText.values_for(identity, fields - [ "email" ])
          values["email_digest"] = identity.address_digest if fields.include?("email")
          digest(values)
        end
        [ contact_id, fingerprint ]
      end
    end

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
