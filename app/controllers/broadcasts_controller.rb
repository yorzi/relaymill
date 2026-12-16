class BroadcastsController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language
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
    no_store if @dispatch || @broadcast.segment_id
    if @broadcast.segment_id && !@dispatch
      @audience = Broadcasts::Audience.new(@broadcast).segment_review
    end
    @summary = Broadcasts::DeliveryReport.new(@dispatch, details: false) if @dispatch
    if @summary&.first_attempt_at && !@summary.current.key?("claiming")
      @review = Broadcasts::PostSendReview.new(current_membership, @dispatch, @summary)
    end
    @after = params[:after].to_s.to_i.clamp(0, 2**63 - 1).nonzero?
    if @dispatch && request.get? && request.headers["X-RelayMill-Report"] == "refresh"
      return render partial: "delivery_header", locals: { status: @broadcast.status }
    end

    @recipients = @broadcast.broadcast_recipients.order(:id)
    @recipients = @recipients.where("id > ?", @after) if @after
    @recipients = @recipients.includes(:contact, :broadcast).limit(51).to_a
    @more = @recipients.size > 50
    @recipients.pop if @more
  end

  def create
    input = params.expect(broadcast: %i[name topic])
    broadcast = @workspace.broadcasts.create!(name: input[:name], topic: input[:topic], channel_type: "email")
    redirect_to workspace_broadcast_path(@workspace, broadcast), status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = t("broadcast_error.name")
    index
    render :index, status: :unprocessable_content
  end

  def update
    input = params.expect(broadcast: %i[subject body_markdown email_format scheduled_at segment_id channel_account_id])
    @broadcast.with_lock do
      attrs = input.slice(:subject, :body_markdown, :email_format)
      attrs[:segment] = @workspace.segments.find(input[:segment_id]) if input[:segment_id].present?
      attrs[:segment] = nil if input.key?(:segment_id) && input[:segment_id].blank?
      if input[:channel_account_id].present?
        sender = @workspace.channel_accounts.find(input[:channel_account_id])
        raise ActiveRecord::RecordNotFound unless sender.draft_sender?
        attrs[:channel_account] = sender
      end
      attrs[:channel_account] = nil if input.key?(:channel_account_id) && input[:channel_account_id].blank?
      if input.key?(:scheduled_at)
        attrs[:scheduled_at] = input[:scheduled_at].present? ? Time.find_zone!("UTC").iso8601(input[:scheduled_at]) : nil
      end
      @broadcast.update!(attrs)
    end
    redirect_to workspace_broadcast_path(@workspace, @broadcast), status: :see_other
  rescue ActiveRecord::RecordInvalid, ArgumentError
    flash.now[:alert] = @broadcast.errors.full_messages.to_sentence.presence || t("broadcast_error.draft")
    show
    render :show, status: :unprocessable_content
  end

  def add_recipient
    @broadcast.add_recipient!(contact_id: params.expect(:contact_id), identity_id: params.expect(:identity_id),
      expected_address_version: params.expect(:address_version).to_s)
    redirect_to workspace_broadcast_path(@workspace, @broadcast), status: :see_other
  rescue Broadcast::InvalidRecipient => error
    flash.now[:alert] = error.is_a?(Broadcast::AddressChanged) ? t("permissions.review_address", locale: current_user.locale) : error.message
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
