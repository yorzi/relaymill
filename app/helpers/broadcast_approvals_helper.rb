module BroadcastApprovalsHelper
  def delivery_result(status, provider)
    t("delivery.events.#{status}", provider: provider, default: :"delivery.events.other")
  end

  def suppression_explanation(reason)
    t("delivery.reasons.#{reason}", default: :"delivery.reasons.other")
  end

  def delivery_time(time)
    time_tag(time, time.utc.strftime("%Y-%m-%d %H:%M:%S UTC"))
  end
end
