module Broadcasts
  class PostSendReview
    class Unavailable < StandardError; end

    MINIMUM = 3
    LIMIT = 5
    RECEIPTS = %w[delivered bounced complained].freeze
    RATES = (%w[provider_accepted] + RECEIPTS + %w[failed unknown unsubscribed]).freeze
    AUTOMATION = { "opened_automated" => "opened_raw", "clicked_automated" => "clicked_raw" }.freeze
    ENGAGEMENT = %w[opened_human clicked_human opened_raw opened_automated clicked_raw clicked_automated].freeze
    Row = Data.define(:broadcast, :started_at, :provider, :counts, :failed_before_attempt)
    Comparison = Data.define(:rate, :prior_rate, :sample, :change, :prior_count, :prior_total)

    attr_reader :setting, :prior_ids, :current, :read_at, :history

    def self.latest_broadcast_id(workspace)
      eligible(workspace).limit(1).pick("deliveries.broadcast_id")
    end

    def self.eligible(workspace)
      scope = workspace.broadcasts.where(channel_type: "email")
      emails = Delivery.where(workspace_id: workspace.id, channel_type: "email", marketing: true)
      pending = emails.where(status: "claiming").where.not(broadcast_id: nil).select(:broadcast_id)
      emails.joins(:delivery_attempts, :broadcast_approval)
        .where(broadcast_id: scope.select(:id), broadcast_approvals: { schedule_state: "sending" })
        .where.not(broadcast_id: pending)
        .group("deliveries.broadcast_id", "deliveries.broadcast_approval_id")
        .order(Arel.sql("MIN(delivery_attempts.started_at) DESC, deliveries.broadcast_id DESC"))
    end

    def self.load(member, broadcast_id)
      # Read every comparison on one snapshot without reserving the SQLite writer.
      Delivery.transaction(joinable: false) do
        broadcast = member.workspace.broadcasts.find(broadcast_id)
        approval = broadcast.broadcast_approvals.find_by!(schedule_state: "sending")
        report = DeliveryReport.new(approval, details: false, links: false)
        new(member, approval, report).tap(&:load_history)
      end
    end

    def initialize(member, approval, report)
      @member = member
      @broadcast = approval.broadcast
      raise Unavailable unless @broadcast.workspace_id == member.workspace_id && @broadcast.channel_type == "email" &&
        report.first_attempt_at && !report.current.key?("claiming")

      @read_at = report.read_at
      @current = row(@broadcast, report)
      @prior_ids = prior_approvals
      @setting = member.workspace.llm_settings.find_by(active: true) if editor?
    end

    # Only the dedicated comparison or an explicit review needs full historical reports.
    def load_history
      previous = BroadcastApproval.includes(:broadcast).where(id: prior_ids).index_by(&:id)
      @history = prior_ids.map do |id|
        approval = previous.fetch(id)
        row(approval.broadcast, DeliveryReport.new(approval, details: false, links: false, at: read_at))
      end
    end

    def editor?
      %w[admin editor].include?(@member.role)
    end

    def available?
      editor? && setting.present? && prior_ids.size >= MINIMUM && !Broadcasts.dispatch_paused?
    end

    def revision
      Digest::SHA256.hexdigest(JSON.generate([ @member.id, @broadcast.id, prior_ids, setting&.cache_key_with_version ]))
    end

    def result_key
      Digest::SHA256.hexdigest(JSON.generate([ revision, aggregates ]))
    end

    # This is the entire variable model input. Keep local navigation, names,
    # dates, identities, URLs and individual events outside the payload.
    def aggregates
      { current: current.counts, previous: history.map(&:counts) }
    end

    def comparison(metric)
      denominator = RATES.include?(metric) ? "attempted" : AUTOMATION.fetch(metric)
      count = current.counts.fetch(metric)
      total = current.counts.fetch(denominator)
      rate = percent(count, total) if count && total.positive?
      prior = history.map(&:counts).select { |counts| counts[metric] && counts[denominator].positive? }
      prior_count = prior.sum { |r| r.fetch(metric) }
      prior_total = prior.sum { |r| r.fetch(denominator) }
      prior_rate = percent(prior_count, prior_total) if prior_total.positive?
      change = (rate - prior_rate).round(1) if rate && prior_rate
      Comparison.new(rate&.round(1), prior_rate&.round(1), prior.size, change, prior_count, prior_total)
    end

    private

    def percent(count, total)
      100.0 * count / total
    end

    # Submission time, not draft creation or a late retry, determines order.
    # A pending claim would change the denominator. Unknown attempts stay in.
    def prior_approvals
      self.class.eligible(@member.workspace)
        .having("MIN(delivery_attempts.started_at) < ? OR (MIN(delivery_attempts.started_at) = ? AND deliveries.broadcast_id < ?)",
          current.started_at, current.started_at, @broadcast.id)
        .limit(LIMIT).pluck("deliveries.broadcast_approval_id")
    end

    def row(broadcast, report)
      counts = { "attempted" => report.attempted, "provider_accepted" => report.accepted, "unsubscribed" => report.unsubscribed }
      counts["failed"] = report.current.fetch("failed", 0) - report.failed_before_attempt
      %w[unknown suppressed].each { |key| counts[key] = report.current.fetch(key, 0) }
      RECEIPTS.each { |key| counts[key] = report.smtp? ? nil : report.receipts.fetch(key, 0) }
      ENGAGEMENT.each { |key| counts[key] = report.engagement&.public_send(key) }
      Row.new(broadcast, report.first_attempt_at, report.provider_name, counts.freeze, report.failed_before_attempt)
    end
  end
end
