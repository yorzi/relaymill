module Broadcasts
  class ApprovalScope
    PAGE_SIZE = 50
    FIELDS = {
      message: %w[subject body_markdown], layout: %w[template_id template_revision_digest],
      sender: %w[channel_account_id], time: %w[scheduled_at_iso8601],
      segment: %w[segment_id segment_predicate_json]
    }.freeze

    attr_reader :previous, :changes, :missing, :original, :added, :removed, :identities, :versions, :input_changes

    def initialize(approval)
      @approval = approval
      @input_changes = {}
      # Rejection also records a decision, but is terminal. Only pending and
      # approved requests can be superseded, and pending has no decision.
      @previous = approval.broadcast.broadcast_approvals.where(id: ...approval.id, status: %w[approved revoked superseded])
        .where.not(decided_by_id: nil).where.not(decided_at: nil)
        .select(:id, :snapshot, :intent, :sender, :recipient_input_digests).order(id: :desc).first
      return unless previous

      compare_settings
      before = recipients(previous.snapshot)
      current = recipients(approval.snapshot)
      return unless before && current

      @original = before
      compare_inputs(current)
      @added = current.keys - before.keys
      @removed = before.keys - current.keys
      @identities = @versions = 0
      (current.keys & before.keys).each do |contact|
        if current[contact].first != before[contact].first
          @identities += 1
        elsif current[contact].last != before[contact].last
          # Address versions belong to an identity, not to the contact.
          @versions += 1
        end
      end
    end

    def next_input_page(page)
      input_changes.each_value.find { |number| number > page.to_i } ||
        input_changes.each_value.find { |number| number != page }
    end

    def pages
      [ 1, @approval.snapshot.size.ceildiv(PAGE_SIZE) ].max
    end

    def page(number)
      @approval.snapshot.slice((number - 1) * PAGE_SIZE, PAGE_SIZE)
    end

    private

    def recipients(snapshot)
      return unless snapshot.is_a?(Array) && snapshot.any?

      snapshot.each_with_object({}) do |row, index|
        return unless row.is_a?(Array) && row.size == 3 && row.all? { |id| /\A[1-9]\d*\z/.match?(id.to_s) }

        contact, identity, version = row.map(&:to_s)
        return if index.key?(contact)

        index[contact] = [ identity, version ]
      end
    end

    # Compare only what the two requests saved. A change of fields alone
    # would change every fingerprint, even if no reader had been edited.
    def compare_inputs(current)
      fields = [ previous, @approval ].map do |request|
        %w[subject body_markdown].flat_map do |key|
          source = request.intent[key]
          return @missing << :personalization unless source.is_a?(String)

          ContactText.new(source).fields
        end.uniq.sort
      end
      return @changes << :personalization if fields.first != fields.last
      return if fields.first.empty? || current.none? { |id, _| original.key?(id) }

      before = verified_inputs(previous, original)
      after = verified_inputs(@approval, current)
      return @missing << :personalization unless before && after

      current.each_key.with_index do |contact, index|
        next unless original.key?(contact) && before[contact] != after[contact]

        @input_changes[contact] = index / PAGE_SIZE + 1
      end
    rescue ContactText::Invalid
      @missing << :personalization
    end

    def verified_inputs(request, recipients)
      inputs = request.recipient_input_digests
      return unless inputs.is_a?(Hash) && inputs.size == recipients.size
      return unless inputs.all? { |id, value| recipients.key?(id) && value.is_a?(String) && /\A[0-9a-f]{64}\z/.match?(value) }
      return unless Intent.digest(inputs) == request.intent["rendered_inputs_digest"]
      return unless Intent.digest(request.snapshot) == request.intent["recipient_snapshot_digest"]

      inputs
    end

    def compare_settings
      @changes = []
      @missing = []
      before = previous.intent
      after = @approval.intent
      FIELDS.each do |name, keys|
        shared = keys.select { |key| before.key?(key) && after.key?(key) }
        changed = shared.any? { |key| before[key] != after[key] }
        complete = shared.size == keys.size
        if name == :sender
          recorded = [ previous.sender, @approval.sender ].all? { |sender| sender["from_address"].present? }
          changed ||= recorded && previous.sender != @approval.sender
          complete &&= recorded
        end
        @changes << name if changed
        @missing << name unless complete || changed
      end
      @changes << :delivery if before["marketing"] != after["marketing"]
    end
  end
end
