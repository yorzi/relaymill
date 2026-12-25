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
        raise BroadcastApproval::InvalidSubmission, I18n.t("broadcast_error.identifier") if value.abs > (2**53 - 1)
      end
    end
    private_class_method :check_numbers!

    # Only a new review needs the rendered message. Reuse the fingerprint
    # scan for personalized drafts and render a fixed message just once.
    def self.input_digests(broadcast, snapshot, previous: nil)
      template = EmailMessage::Template.new(broadcast, review: block_given? && snapshot.size > 1)
      fields = template.fields
      if fields.empty?
        yield template.render(nil) if block_given?
        return {}
      end

      contact_fields = fields - [ "email" ]
      include_email = fields.include?("email")
      scope = ChannelIdentity.where(workspace_id: broadcast.workspace_id, channel_type: broadcast.channel_type)
      inputs = {}
      snapshot.each_slice(500) do |rows|
        batch = scope.where(id: rows.map(&:second))
        unless block_given?
          projected = projected_inputs(batch, rows, contact_fields, include_email, previous)
          if projected
            inputs.merge!(projected)
            next
          end
        end

        batch = batch.preload(:contact) if contact_fields.any?
        identities = batch.index_by { |identity| [ identity.contact_id.to_s, identity.id.to_s ] }
        rows.each do |contact_id, identity_id, version|
          identity = identities[[ contact_id, identity_id ]]
          original = previous&.[](contact_id)
          inputs[contact_id] = fingerprint(identity, contact_fields, include_email, original) do
            identity&.recipient_status(topic: broadcast.topic, version: version.to_i) != :permission_recorded
          end
          yield template.render(identity), identity.contact_id if block_given?
        end
      end
      inputs
    end

    # A new review compares fresh digests with the rendered request under
    # the lock. Only an existing approval may retain a changed input after
    # permission loss. Use the full model check for that decision and for
    # any missing or blank value.
    def self.projected_inputs(batch, rows, contact_fields, include_email, previous)
      batch = batch.joins(:contact) if contact_fields.any?
      columns = contact_fields.map { |field| Contact.arel_table[field] }
      columns << :address_digest if include_email
      keys = include_email ? contact_fields + [ "email_digest" ] : contact_fields
      values_by_reader = batch.pluck(:contact_id, :id, *columns).to_h do |contact_id, id, *values|
        [ [ contact_id.to_s, id.to_s ], values ]
      end

      rows.to_h do |contact_id, identity_id, _|
        values = values_by_reader[[ contact_id, identity_id ]]
        return if !values || values.any?(&:blank?)

        current = digest(keys.zip(values).to_h)
        return if previous && previous[contact_id] != current

        [ contact_id, current ]
      end
    end
    private_class_method :projected_inputs

    def self.input_matches?(identity, fields, expected)
      fingerprint(identity, fields - [ "email" ], fields.include?("email"), nil) == expected
    rescue ContactText::Invalid
      false
    end

    # Recheck eligibility here only for changed or missing inputs. A blocked
    # reader retains the approved digest. A claim separately checks consent
    # even when the personalized inputs still match.
    def self.fingerprint(identity, contact_fields, include_email, original, &blocked)
      raise ContactText::Invalid, I18n.t("broadcast_error.identity") unless identity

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

    # One entry per submission scan. Only the two immutable parts of the
    # approval can repeat. Compare both freshly loaded values in full,
    # including order and types. Never reuse a permission or a decision.
    class AudienceDigests
      def fetch(snapshot, inputs)
        key = [ snapshot, inputs ]
        return @digests if key.eql?(@key)

        digests = key.map { |part| Intent.digest(part).freeze }.freeze
        @key = key.deep_dup
        @digests = digests
      end
    end

    def self.fields(broadcast, snapshot, input_digests, audience_cache: nil)
      recipients, rendered = audience_cache.fetch(snapshot, input_digests) if audience_cache
      fields = {
        "workspace_id" => broadcast.workspace_id.to_s, "broadcast_id" => broadcast.id.to_s,
        "channel_account_id" => broadcast.channel_account_id&.to_s, "channel_type" => broadcast.channel_type,
        "topic" => broadcast.topic, "subject" => broadcast.subject, "body_markdown" => broadcast.body_markdown,
        "template_id" => ("studio_letter" if broadcast.email_format == "studio_letter"),
        "template_revision_digest" => (StudioLetter::REVISION if broadcast.email_format == "studio_letter"),
        "rendered_inputs_digest" => rendered || digest(input_digests),
        "segment_id" => broadcast.segment_id&.to_s, "segment_predicate_json" => broadcast.segment&.predicate,
        "recipient_snapshot_digest" => recipients || digest(snapshot), "target_kind" => "contact",
        "channel_destination_snapshot_digest" => nil, "scheduled_at_iso8601" => broadcast.scheduled_at&.utc&.iso8601(6)
      }
      profile = MarketingProfile.for(broadcast.channel_account)
      fields["marketing"] = profile if profile
      fields
    end
  end
end
