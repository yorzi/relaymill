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

    def self.fields(broadcast, snapshot)
      {
        "workspace_id" => broadcast.workspace_id.to_s, "broadcast_id" => broadcast.id.to_s,
        "channel_account_id" => broadcast.channel_account_id&.to_s, "channel_type" => broadcast.channel_type,
        "topic" => broadcast.topic, "subject" => broadcast.subject, "body_markdown" => broadcast.body_markdown,
        "template_id" => nil, "template_revision_digest" => nil, "rendered_inputs_digest" => digest({}),
        "segment_id" => broadcast.segment_id&.to_s, "segment_predicate_json" => broadcast.segment&.predicate,
        "recipient_snapshot_digest" => digest(snapshot), "target_kind" => "contact",
        "channel_destination_snapshot_digest" => nil, "scheduled_at_iso8601" => broadcast.scheduled_at&.utc&.iso8601(6)
      }
    end
  end
end
