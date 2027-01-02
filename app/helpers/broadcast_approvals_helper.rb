module BroadcastApprovalsHelper
  # A read-only warning, even before a worker rechecks the full approval.
  def studio_layout_changed?(approval)
    approval.status.in?(%w[pending approved superseded]) && approval.intent["template_id"] == "studio_letter" &&
      approval.intent["template_revision_digest"] != Broadcasts::StudioLetter::REVISION
  end

  def restore_checkpoint(locale: I18n.locale)
    checkpoint = Rails.application.config.x.restore_review.checkpoint_at&.getutc
    return t("entry.restore_base", locale:) unless checkpoint

    stamp = tag.time(checkpoint.strftime("%F %T UTC"), datetime: checkpoint.iso8601(6))
    safe_join([ t("entry.restore_replayed", locale:), stamp ], " ")
  end

  def restored_report_note(approval)
    return unless Broadcasts.restore_review?

    title = tag.strong("#{t("entry.restore_review")} · #{t("reviews.request", number: approval.id)}")
    tag.p(safe_join([ title, restore_checkpoint, t("delivery.copy_scope") ], tag.br), class: "report-copy")
  end

  def delivery_result(status, provider)
    t("delivery.events.#{status}", provider: provider, default: :"delivery.events.other")
  end

  def preparation_failure_note(total)
    tag.p(t("review.before_attempt", total: total), class: "field-help") if total.positive?
  end

  def empty_receipt_note(report, request_id)
    return unless report.filter.in?(%w[unconfirmed awaiting_feedback]) && report.attempted.positive?

    label = if report.after.positive?
      t("delivery.filtered_first")
    elsif report.available_filters.assoc("accepted")
      t("delivery.actions.accepted")
    end
    message = t("delivery.find_attempt", request: t("reviews.request", number: request_id),
      all: t("delivery.all"), recipients: t("delivery.recipients"))
    message = "#{t("delivery.check_first", label:)} #{message}" if label
    tag.p(safe_join([ tag.strong(t("delivery.empty_receipt_warning")), tag.br, message ]), class: "field-help")
  end

  def suppression_explanation(reason)
    t("delivery.reasons.#{reason}", default: :"delivery.reasons.other")
  end

  def delivery_attempt_reference(approval, delivery, attempt, selected_id)
    label = t("delivery.attempt", id: attempt.id)
    return tag.mark(label) if attempt.id == selected_id
    return label unless approval.schedule_state == "sending" && delivery.broadcast_approval_id == approval.id

    path = workspace_broadcast_approval_path(delivery.workspace_id, approval.broadcast_id, approval,
      attempt: attempt.id, anchor: "delivery-report")
    link_to label, path, aria: { label: t("delivery.open_attempt", attempt: label) }, data: { turbo_prefetch: false }
  end

  def delivery_time(time)
    time_tag(time, time.utc.strftime("%Y-%m-%d %H:%M:%S UTC"))
  end
end
