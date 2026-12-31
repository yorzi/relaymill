module ReportSummaryHelper
  CURRENT_STATES = %w[delivered provider_accepted claiming unknown failed bounced complained suppressed].freeze

  # A scheduled request may only have rows for inherited suppressions. Neither
  # attempts nor receipts partition the audience, and detail pages are filtered.
  def report_distribution(current, total)
    return if total.zero? || (current.keys - CURRENT_STATES).any?

    missing = total - current.values.sum
    return if missing.negative?

    counts = current.slice(*CURRENT_STATES)
    counts["unrecorded"] = missing if missing.positive?
    counts
  end

  # A receipt filter can match someone whose current status has since changed.
  def report_state_filters(report)
    report.available_filters.filter_map do |filter, _|
      state = Broadcasts::DeliveryReport::FILTERS[filter]
      [ state, filter ] if state
    end.to_h
  end
end
