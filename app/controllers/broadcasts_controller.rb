class BroadcastsController < ApplicationController
  before_action :require_workspace_member
  before_action :require_editor, only: %i[create update add_recipient]
  before_action :load_broadcast, only: %i[show update add_recipient]

  def index
    drafts = @workspace.broadcasts.order(id: :desc)
    drafts = drafts.where("id < ?", params[:before].to_i) if params[:before].present?
    @broadcasts = drafts.limit(51).to_a
    @more = @broadcasts.size > 50
    @broadcasts.pop if @more
  end

  def show
    @dispatch = @broadcast.broadcast_approvals.find_by(schedule_state: "sending")
    @summary = Broadcasts::DeliveryReport.new(@dispatch, details: false) if @dispatch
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

  def update
    input = params.expect(broadcast: %i[subject body_markdown email_format scheduled_at segment_id channel_account_id])
    @broadcast.with_lock do
      attrs = input.slice(:subject, :body_markdown, :email_format)
      attrs[:segment] = @workspace.segments.find(input[:segment_id]) if input[:segment_id].present?
      attrs[:segment] = nil if input.key?(:segment_id) && input[:segment_id].blank?
      attrs[:channel_account] = @workspace.channel_accounts.find(input[:channel_account_id]) if input[:channel_account_id].present?
      attrs[:channel_account] = nil if input.key?(:channel_account_id) && input[:channel_account_id].blank?
      if input.key?(:scheduled_at)
        attrs[:scheduled_at] = input[:scheduled_at].present? ? Time.find_zone!("UTC").iso8601(input[:scheduled_at]) : nil
      end
      @broadcast.update!(attrs)
    end
    redirect_to workspace_broadcast_path(@workspace, @broadcast), status: :see_other
  rescue ActiveRecord::RecordInvalid, ArgumentError
    flash.now[:alert] = @broadcast.errors.full_messages.to_sentence.presence || "Check the subject, body and UTC schedule."
    show
    render :show, status: :unprocessable_content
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
