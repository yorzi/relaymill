module BroadcastApprovalsHelper
  def delivery_filter_label(filter)
    { "unconfirmed" => "unconfirmed", "awaiting_feedback" => "accepted without feedback",
      "delivered" => "delivered", "bounced" => "with hard bounces", "complained" => "with complaints",
      "failed" => "failed", "suppressed" => "suppressed", "unsubscribed" => "unsubscribed" }.fetch(filter)
  end

  def delivery_filter_action(filter)
    return "Show only recipients with a delivery receipt" if filter == "delivered"
    return "Show only recipients #{delivery_filter_label(filter)}" if %w[bounced complained].include?(filter)

    "Show only #{delivery_filter_label(filter)}"
  end

  def delivery_result(status, provider)
    { "unknown" => "Awaiting confirmation", "provider_accepted" => "Accepted by #{provider}", "bounced" => "Hard bounce",
      "complained" => "Complaint", "claiming" => "Claimed locally", "delivered" => "Delivered", "failed" => "Failed",
      "suppressed" => "Suppressed" }.fetch(status, "Unavailable")
  end

  def suppression_explanation(reason)
    { "unsubscribed" => "Unsubscribed", "suppressed" => "Address suppressed", "address_changed" => "Address changed",
      "no_permission" => "No permission", "identity_removed" => "Identity removed", "approval_invalid" => "Approval no longer valid",
      "inactive_schedule" => "Inactive schedule", "target_mismatch" => "Recipient or sender changed" }.fetch(reason, "Blocked")
  end

  def delivery_time(time)
    time_tag(time, time.utc.strftime("%Y-%m-%d %H:%M:%S UTC"))
  end
end
