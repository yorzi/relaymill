module Broadcasts
  class DeliveryReport
    PAGE_SIZE = 25
    FILTERS = { "awaiting_submission" => "claiming", "unconfirmed" => "unknown",
      "awaiting_feedback" => "provider_accepted",
      "failed" => "failed", "suppressed" => "suppressed" }.freeze
    RECEIPT_EVENTS = %w[delivered bounced complained].freeze
    ATTEMPT_FILTERS = %w[accepted retried unsubscribed].freeze
    attr_reader :attempted, :failed_before_attempt, :first_attempt_at, :engagement, :current, :accepted, :unsubscribed, :receipts, :rows, :more, :filter, :after, :read_at

    def initialize(approval, filter: nil, after: nil, attempt_id: nil, details: true, links: true, at: nil)
      @provider = approval.sender.fetch("provider")
      @filter = filter if filters.key?(filter) || ATTEMPT_FILTERS.include?(filter) || (!smtp? && RECEIPT_EVENTS.include?(filter))
      @after = after.to_s.to_i.clamp(0, 2**63 - 1)
      scope = approval.delivery_rows
      # Keep counts and details on one deferred snapshot so callbacks can commit.
      Delivery.transaction(joinable: false) do
        @read_at = at || Time.current
        @current = scope.group(:status).count
        if approval.intent["marketing"]
          attempts = DeliveryAttempt.where(delivery_id: scope.select(:id))
          @attempted = attempts.distinct.count(:delivery_id)
          # The failed filter includes preparation errors. Only attempted deliveries enter rates.
          @failed_before_attempt = if current.key?("failed")
            scope.where(status: "failed").where.missing(:delivery_attempts).count
          else
            0
          end
          @first_attempt_at = attempts.minimum(:started_at)
          if approval.intent.dig("marketing", "track_engagement") == true && approval.intent["template_id"] == "studio_letter"
            @engagement = EngagementReport.new(attempts, read_at, links: links)
          end
          # A later receipt changes the delivery status, but the original
          # acceptance must remain visible in both the total and the list.
          @acceptances = attempts.where.not(provider_message_id: nil).or(attempts.where(outcome: "provider_accepted"))
          @accepted = @acceptances.distinct.count(:delivery_id)
          # A second retry must not add another recipient to the report.
          @retries = attempts.where.not(retry_of_id: nil)
          @retried = @retries.distinct.count(:delivery_id)
          @withdrawals = attempts.where.not(unsubscribed_at: nil)
          @unsubscribed = @withdrawals.distinct.count(:delivery_id)
          @receipt_rows = DeliveryReceipt.joins(:delivery_attempt).where(delivery_attempt_id: attempts.select(:id))
          @receipts = @receipt_rows.group(:event).distinct.count("delivery_attempts.delivery_id")
          if attempt_id
            # Keep inherited suppressions in the totals, but match only this request's attempts.
            scope = scope.where(broadcast_approval_id: approval.id,
              id: DeliveryAttempt.where(id: attempt_id).select(:delivery_id))
          end
          load_page(scope) if details
        end
      end
    end

    def first_receipts(attempt)
      @by_attempt.fetch(attempt.id, []).sort_by(&:last)
    end

    def smtp?
      @provider == "smtp"
    end

    def provider_name
      ChannelAccount.provider_name(@provider)
    end

    def pending_while_paused?
      current.fetch("claiming", 0).positive? && Broadcasts.dispatch_paused?
    end

    def available_filters
      choices = filters.filter_map do |key, status|
        [ key, current[status] ] if key != filter && current[status]
      end
      choices << [ "accepted", accepted ] if accepted&.positive? && filter != "accepted"
      unless smtp?
        RECEIPT_EVENTS.each do |event|
          choices << [ event, receipts[event] ] if event != filter && receipts&.key?(event)
        end
      end
      choices << [ "retried", @retried ] if @retried&.positive? && filter != "retried"
      choices << [ "unsubscribed", unsubscribed ] if unsubscribed&.positive? && filter != "unsubscribed"
      choices
    end

    private

    def filters
      smtp? ? FILTERS.except("awaiting_feedback") : FILTERS
    end

    def load_page(scope)
      if filter == "accepted"
        scope = scope.where(id: @acceptances.select(:delivery_id))
      elsif filter == "retried"
        scope = scope.where(id: @retries.select(:delivery_id))
      elsif filter == "unsubscribed"
        scope = scope.where(id: @withdrawals.select(:delivery_id))
      elsif RECEIPT_EVENTS.include?(filter)
        # One delivery may be reported as delivered and later as a complaint.
        # Keep both events findable without duplicating recipients on a page.
        scope = scope.where(id: @receipt_rows.where(event: filter).select("delivery_attempts.delivery_id"))
      elsif filter
        scope = scope.where(status: FILTERS.fetch(filter))
      end
      @rows = scope.where("id > ?", after).order(:id).limit(PAGE_SIZE + 1).preload(:delivery_attempts).to_a
      @more = rows.size > PAGE_SIZE
      rows.pop if more

      ids = rows.flat_map { |row| row.delivery_attempts.map(&:id) }
      @by_attempt = {}
      times = DeliveryReceipt.where(delivery_attempt_id: ids).group(:delivery_attempt_id, :event).minimum(:received_at)
      times.each do |(id, event), time|
        (@by_attempt[id] ||= []) << [ event, time ]
      end
    end
  end
end
