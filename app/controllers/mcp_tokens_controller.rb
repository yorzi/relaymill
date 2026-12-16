class McpTokensController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language

  def index
    @tokens = McpToken.active.where(membership: current_membership).preload(:membership).order(id: :desc)
  end

  def create
    @raw = McpToken.issue!(current_membership, writable: params[:access] == "write")
    response.set_header("Cache-Control", "no-store")
    render :created, status: :created
  end

  def destroy
    token = McpToken.where(membership: current_membership).find(params[:id])
    token.update!(revoked_at: Time.current)
    redirect_to workspace_mcp_tokens_path(@workspace), status: :see_other, notice: t("mcp_access.revoked", id: token.id)
  end
end
