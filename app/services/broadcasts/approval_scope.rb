module Broadcasts
  class ApprovalScope
    PAGE_SIZE = 50
    FIELDS = {
      message: %w[subject body_markdown], layout: %w[template_id template_revision_digest],
      sender: %w[channel_account_id], time: %w[scheduled_at_iso8601],
      segment: %w[segment_id segment_predicate_json]
    }.freeze

    attr_reader :previous, :changes, :missing, :original, :added, :removed, :identities, :versions

    def initialize(approval)
      @approval = approval
      # Rejection also records a decision, but is terminal. Only pending and
      # approved requests can be superseded, and pending has no decision.
      @previous = approval.broadcast.broadcast_approvals.where(id: ...approval.id, status: %w[approved revoked superseded])
        .where.not(decided_by_id: nil).where.not(decided_at: nil)
        .select(:id, :snapshot, :intent, :sender).order(id: :desc).first
      return unless previous

      compare_settings
      before = recipients(previous.snapshot)
      current = recipients(approval.snapshot)
      return unless before && current

      @original = before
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
