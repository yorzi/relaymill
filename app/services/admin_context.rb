class AdminContext
  def resolve(controller)
    login = Session.from_request(controller)
    return unless login
    context_for(login.user.memberships.find_by(workspace_id: controller.session[:workspace_id]))
  end

  def resolve_job(actor_ref:, tenant_ref:, security_version:)
    user_id = actor_ref.to_s[/\Araa:actor:User:([1-9]\d*)\z/, 1]
    workspace_id = tenant_ref.to_s[/\Araa:tenant:Workspace:([1-9]\d*)\z/, 1]
    return unless user_id && workspace_id

    context = context_for(Membership.find_by(user_id: user_id, workspace_id: workspace_id))
    context if context.security_version == security_version
  end

  private

  def context_for(member)
    raise RailsAiAdmin::AccessDenied, "FORBIDDEN" unless member&.role == "admin"
    RailsAiAdmin::Context.new(actor: member.user, tenant: member.workspace, security_version: "#{member.id}:#{member.updated_at.utc.iso8601(6)}")
  end
end
