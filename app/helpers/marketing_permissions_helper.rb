module MarketingPermissionsHelper
  def current_permission_statuses
    @identity.marketing_permissions.where(address_version: @identity.address_version).order(:topic).index_with do |permission|
      @identity.recipient_status(topic: permission.topic, version: permission.address_version)
    end
  end

  def available_permission_drafts(topics)
    selected = BroadcastRecipient.where(workspace_id: @workspace.id, contact_id: @contact.id)
    started = BroadcastApproval.where(schedule_state: "sending")
    @workspace.broadcasts.select(:id, :name, :topic, :segment_id).where(channel_type: @identity.channel_type, topic: topics)
      .where.not(id: selected.select(:broadcast_id)).where.not(id: started.select(:broadcast_id)).order(id: :desc).load
  end

  def tracking_summary(consent, status)
    return :off unless consent
    return :expired if consent.retain_until <= Time.current
    return :blocked unless status == :permission_recorded
    :recorded
  end
end
