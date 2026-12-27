class McpTokensController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language

  def index
    no_store
    @tokens = McpToken.active.where(membership: current_membership).preload(:membership, oauth_access_token: :application).order(id: :desc)
  end

  def create
    writable = request.request_parameters["access"] == "write"
    choices = McpToken.broadcast_choices(request.request_parameters, read: true, write: writable)
    unless choices
      return redirect_to workspace_mcp_tokens_path(@workspace), status: :see_other, notice: t("mcp_access.invalid")
    end

    @raw = McpToken.issue!(current_membership, writable: writable, **choices) { |token| @token = token }
    response.set_header("Cache-Control", "no-store")
    render :created, status: :created
  end

  def destroy
    token = McpToken.where(membership: current_membership).find(params[:id])
    token.revoke!
    flash[:mcp_schedule_workspace] = @workspace.id if token.broadcast_scheduling?
    message = ENV["RELAYMILL_RESTORE_REVIEW"] == "1" ? "mcp_access.restore_revoked" : "mcp_access.revoked"
    redirect_to workspace_mcp_tokens_path(@workspace), status: :see_other, notice: t(message, id: token.id)
  end
end
