class AdminContext
  def resolve(controller)
    login = Session.from_request(controller)
    return unless login
    member = login.user.memberships.find_by(workspace_id: controller.session[:workspace_id])
    raise RailsAiAdmin::AccessDenied, "FORBIDDEN" unless member&.role == "admin"

    RailsAiAdmin::Context.new(actor: login.user, tenant: member.workspace, security_version: "#{member.id}:#{member.updated_at.utc.iso8601(6)}")
  end
end
