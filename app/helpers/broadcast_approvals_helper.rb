module BroadcastApprovalsHelper
  # A read-only warning, even before a worker rechecks the full approval.
  def studio_layout_changed?(approval)
    approval.status.in?(%w[pending approved superseded]) && approval.intent["template_id"] == "studio_letter" &&
      approval.intent["template_revision_digest"] != Broadcasts::StudioLetter::REVISION
  end

  def delivery_result(status, provider)
    t("delivery.events.#{status}", provider: provider, default: :"delivery.events.other")
  end

  def preparation_failure_note(total)
    tag.p(t("review.before_attempt", total: total), class: "field-help") if total.positive?
  end

  def suppression_explanation(reason)
    t("delivery.reasons.#{reason}", default: :"delivery.reasons.other")
  end

  def delivery_time(time)
    time_tag(time, time.utc.strftime("%Y-%m-%d %H:%M:%S UTC"))
  end
end
