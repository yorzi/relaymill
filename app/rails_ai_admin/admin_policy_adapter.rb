class AdminPolicyAdapter < RailsAiAdmin::Authorization::Adapter
  WORKSPACE_OWNED = %i[contacts channel_identities broadcasts deliveries suppressions address_suppressions].freeze

  def scope(context:, resource:, relation:)
    return relation.none unless administrator?(context)

    case resource.key
    when :workspaces then relation.where(id: context.tenant.id)
    when :broadcast_approvals then relation.where(broadcast_id: context.tenant.broadcasts.select(:id)).preload(:broadcast)
    when *WORKSPACE_OWNED then relation.where(workspace_id: context.tenant.id)
    else relation.none
    end
  end

  def allowed?(context:, resource:, action:, record: nil)
    return false unless administrator?(context)
    case action
    when :index, :show
      return false unless known?(resource)
    when :create
      return false unless resource.key == :contacts
    when :update
      return false unless resource.key == :workspaces
    else
      return false
    end
    return true unless record

    case resource.key
    when :workspaces then record.id == context.tenant.id
    when :broadcast_approvals then record.broadcast.workspace_id == context.tenant.id
    else record.workspace_id == context.tenant.id
    end
  end

  def fields(context:, resource:, action:, record: nil)
    return [] unless administrator?(context)
    if resource.key == :contacts
      return %i[id name locale created_at] if action == :read
      return %i[email name locale] if action == :write && record&.new_record?
      return []
    end
    return resource.fields.map(&:name) if action == :read && known?(resource)
    return [ :name ] if resource.key == :workspaces && action == :write

    []
  end

  def import_records?(context:, resource:)
    resource.key == :contacts && administrator?(context)
  end

  # Keep general resource exports denied. The host report has its own
  # fixed, redacted projection, narrower than the admin detail view.
  def contact_report?(context:)
    administrator?(context)
  end

  def view_history?(context:, resource:, record:)
    resource.key == :workspaces && allowed?(context: context, resource: resource, action: :show, record: record)
  end

  private

  def administrator?(context)
    context.actor.is_a?(User) && context.tenant.is_a?(Workspace) &&
      Membership.exists?(user: context.actor, workspace: context.tenant, role: "admin")
  end

  def known?(resource)
    WORKSPACE_OWNED.include?(resource.key) || %i[workspaces broadcast_approvals].include?(resource.key)
  end
end
