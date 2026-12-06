class BroadcastsController < ApplicationController
  before_action :require_workspace_member
  before_action :require_editor, only: %i[create add_recipient]
  before_action :load_broadcast, only: %i[show add_recipient]

  def index
    drafts = @workspace.broadcasts.order(id: :desc)
    drafts = drafts.where("id < ?", params[:before].to_i) if params[:before].present?
    @broadcasts = drafts.limit(51).to_a
    @more = @broadcasts.size > 50
    @broadcasts.pop if @more
  end

  def show
    @recipients = @broadcast.broadcast_recipients.order(:id)
    @recipients = @recipients.where("id > ?", params[:after].to_i) if params[:after].present?
    @recipients = @recipients.includes(:contact, :broadcast).limit(51).to_a
    @more = @recipients.size > 50
    @recipients.pop if @more
  end

  def create
    input = params.expect(broadcast: %i[name topic])
    broadcast = @workspace.broadcasts.create!(name: input[:name], topic: input[:topic], channel_type: "email")
    redirect_to workspace_broadcast_path(@workspace, broadcast), status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = "Enter a draft name and a lowercase topic key."
    index
    render :index, status: :unprocessable_content
  end

  def add_recipient
    @broadcast.add_recipient!(contact_id: params.expect(:contact_id), identity_id: params.expect(:identity_id))
    redirect_to workspace_broadcast_path(@workspace, @broadcast), status: :see_other
  rescue Broadcast::InvalidRecipient => error
    flash.now[:alert] = error.message
    show
    render :show, status: :unprocessable_content
  end

  private

  def load_broadcast
    @broadcast = @workspace.broadcasts.find(params[:id])
  end

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end
end
