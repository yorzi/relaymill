module SequencesHelper
  def commerce_trigger(topic)
    t(topic == "checkout_expired" ? "flow.expired_source" : "flow.order_source")
  end

  def sequence_step_state(entry, step, delivery, current)
    return delivery.status if delivery
    return "stopped" if entry.status == "stopped"
    if step.position > entry.current_step.position
      return "wait_unknown" if current&.status == "unknown"
      return "wait_failed" if current&.status == "failed"

      return "waiting"
    end
    return "paused" if entry.status == "paused" || Broadcasts.dispatch_paused?

    "scheduled"
  end

  def sequence_retry?(entry, delivery)
    return false unless current_membership.can_retry_delivery? && !Broadcasts.dispatch_paused?
    return false unless entry.status == "running" && entry.current_step_id == delivery.sequence_step_id && delivery.retryable?

    !@changed && !@expired && @version.status == "approved" && !entry.deadline_reached?(Time.current) && !entry.eligibility
  end
end
