module BroadcastStepsHelper
  # A draft may have a past, inactive schedule. Keep its history separate from the
  # currently displayed request, including when a reviewer is reading an old copy.
  def broadcast_steps(page:, approval:, blocked:)
    draft = page.in?([ :draft, :readonly ])
    confirm = page == :confirm
    scheduled = approval&.schedule_state.present?
    valid = approval&.status == "approved" && !blocked
    report = draft ? @dispatch.present? : scheduled
    review = approval && workspace_broadcast_approval_path(@workspace, @broadcast, approval)
    message = if page == :readonly
      workspace_broadcast_preview_path(@workspace, @broadcast)
    elsif confirm
      "#{review}#scope-title"
    else
      draft ? "#letter-copy" : "#scope-title"
    end
    decision = if blocked
      t("letter_steps.recheck")
    elsif approval
      "##{approval.id} · #{t("flow.#{approval.status}")}"
    else
      t("letter_steps.unsubmitted")
    end
    review_link = if confirm
      review
    else
      draft ? "#letter-history" : "#letter-request"
    end
    time, time_link = if confirm
      [ :confirm_time, "#schedule-time" ]
    elsif scheduled
      [ valid ? :recorded : :inactive, draft ? "#{review}#approval-time" : "#approval-time" ]
    else
      [ :unset, nil ]
    end
    current = if approval&.schedule_state == "sending"
      :results
    elsif confirm || (scheduled && valid)
      :schedule
    else
      draft ? :write : :review
    end

    frozen = !draft || @dispatch.present?
    audience = frozen ? t("letter_steps.frozen", count: approval.snapshot.size) : saved_audience_label
    steps = [
      [ :write, t(frozen ? "letter_steps.submitted" : "letter_steps.saved"), message, frozen ],
      [ :audience, audience, confirm ? "#schedule-scope" : "#audience-heading", frozen ],
      [ :review, decision, review_link, valid ],
      [ :schedule, t("letter_steps.#{time}"), time_link, scheduled && valid ],
      [ :results, t(report ? "letter_steps.report" : "letter_steps.later"), report && (draft ? "#delivery-summary" : "#delivery-report") ]
    ]
    steps.map do |name, detail, target, done|
      { name:, detail:, target:, done:, current: current == name }
    end
  end

  def segment_remedy(reason)
    key = case reason
    when :unsubscribed, :suppressed then :exclude
    when :no_permission then :permission
    else :address
    end
    t("letter_steps.#{key}", locale: current_user.locale)
  end

  private

  def saved_audience_label
    return t("letter_steps.manual") unless @audience
    return t("letter_steps.empty") if @audience.count.zero?
    return t("letter_steps.ready", count: @audience.eligible) if @audience.ready?

    t("letter_steps.check", count: @audience.count - @audience.eligible)
  end
end
