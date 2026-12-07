class BroadcastPreviewsController < ApplicationController
  before_action :require_workspace_member

  def show
    @broadcast = @workspace.broadcasts.find(params[:broadcast_id])
    identities = ChannelIdentity.where(workspace: @workspace, channel_type: "email").includes(:contact)
    @identity = identities.find(params[:identity_id]) if params[:identity_id].present?
    page = identities.order(:id)
    page = page.where("id > ?", params[:after].to_i) if params[:after].present?
    @identities = page.limit(9).to_a
    @more = @identities.size > 8
    @identities.pop if @more
    @identity ||= @identities.first
    return unless @identity

    @subject = Broadcasts::ContactText.new(@broadcast.subject).render(@identity)
    @body = Broadcasts::ContactText.new(@broadcast.body_markdown).render(@identity)
  rescue Broadcasts::ContactText::Invalid => error
    @render_error = error.message
    render :show, status: :unprocessable_content
  end
end
