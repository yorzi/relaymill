module MarketingPermissionsHelper
  def available_permission_drafts(statuses)
    topics = statuses.select { |_, status| status == :permission_recorded }.keys
    selected = BroadcastRecipient.where(workspace_id: @workspace.id, contact_id: @contact.id)
    started = BroadcastApproval.where(schedule_state: "sending")
    @workspace.broadcasts.where(channel_type: @identity.channel_type, topic: topics)
      .where.not(id: selected.select(:broadcast_id)).where.not(id: started.select(:broadcast_id)).order(id: :desc)
  end

  def tracking_summary(consent, status)
    return :off unless consent
    return :expired if consent.retain_until <= Time.current
    return :blocked unless status == :permission_recorded
    :recorded
  end
end
