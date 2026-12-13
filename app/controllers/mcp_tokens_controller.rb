class McpTokensController < ApplicationController
  before_action :require_workspace_member

  def index
    @tokens = McpToken.active.where(membership: current_membership).order(id: :desc)
  end

  def create
    @raw = McpToken.issue!(current_membership, writable: params[:access] == "write")
    response.set_header("Cache-Control", "no-store")
    render :created, status: :created
  end

  def destroy
    McpToken.where(membership: current_membership).find(params[:id]).update!(revoked_at: Time.current)
    redirect_to workspace_mcp_tokens_path(@workspace), status: :see_other
  end
end
