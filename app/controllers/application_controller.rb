class ApplicationController < ActionController::Base
  before_action :require_authentication
  helper_method :current_user, :current_membership

  private

  def require_workspace_member
    return head :not_found unless current_membership
    return confirm_workspace_link unless current_membership.workspace_id.to_s == params[:workspace_id]

    @workspace = current_membership.workspace
  end

  def confirm_workspace_link
    link = WorkspaceLink.read(request)
    target = link&.membership(current_user)
    return head :not_found unless target

    no_store
    @target_workspace = target.workspace
    @switch_token = SecureRandom.urlsafe_base64
    session[:workspace_switch] = { token: @switch_token, login: current_session.id, user: current_user.id,
      source: current_membership.cache_key_with_version, target: target.cache_key_with_version,
      expires: 5.minutes.from_now.to_i, link: link.to_h }
    I18n.with_locale(current_user.locale) { render "workspaces/confirm_switch", layout: "application" }
  end

  def use_member_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end

  def require_workspace_admin
    require_workspace_member
    head :forbidden unless performed? || current_membership.role == "admin"
  end

  def current_session
    @current_session ||= Session.from_request(self)
  end

  def current_user
    current_session&.user
  end

  def current_membership
    @current_membership ||= current_user&.memberships&.find_by(workspace_id: session[:workspace_id])
  end

  def require_authentication
    return if current_user

    remember_return_path
    redirect_to main_app.new_session_path
  end

  def remember_return_path
    session[:return_after_login] = WorkspaceLink.login_path(request) if request.get? || request.head?
  end

  def destination_after_login
    path = session[:return_after_login]
    path if path&.start_with?("/") && url_from(path)
  end

  def start_session(user)
    current_session&.destroy!
    reset_session
    session[:login_id] = user.sessions.create!.id
    session[:workspace_id] = user.memberships.order(:id).pick(:workspace_id)
  end
end
