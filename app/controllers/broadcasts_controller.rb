class BroadcastsController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language
  before_action :require_editor, only: %i[create update add_recipient]
  before_action :load_broadcast, only: %i[show update add_recipient]

  def index
    no_store
    drafts = @workspace.broadcasts.select(:id, :name, :topic).order(id: :desc)
    drafts = drafts.where("id < ?", params[:before].to_i) if params[:before].present?
    @broadcasts = drafts.limit(51).to_a
    @more = @broadcasts.size > 50
    @broadcasts.pop if @more
    @states = Broadcasts::ListStates.for(@broadcasts, @workspace.id)
  end

  def show
    @dispatch = @broadcast.broadcast_approvals.find_by(schedule_state: "sending")
    no_store
    if flash[:subject_issue]&.first(2) == [ @workspace.id, @broadcast.id ] && current_membership.role != "viewer"
      @subject_error = true
      @subject_contact_id = @workspace.contacts.where(id: flash[:subject_issue].last).pick(:id)
    end
    if @broadcast.segment_id && !@dispatch
      @audience = Broadcasts::Audience.new(@broadcast).segment_review
    end
    @summary = Broadcasts::DeliveryReport.new(@dispatch, details: false) if @dispatch
    @review_warning = @dispatch.id if @dispatch&.requires_new_decision?
    @broadcast_status = if @summary
      Broadcast.submission_status(@dispatch, @summary.current.keys, blocked: @review_warning.present?)
    else
      @broadcast.status
    end
    if @summary&.first_attempt_at && !@summary.current.key?("claiming")
      @review = Broadcasts::PostSendReview.new(current_membership, @dispatch, @summary)
    end
    @after = params[:after].to_s.to_i.clamp(0, 2**63 - 1).nonzero?
    if @dispatch && request.get? && request.headers["X-RelayMill-Report"] == "refresh"
      return render partial: "delivery_header", locals: { status: @broadcast_status }
    end

    @history = @broadcast.broadcast_approvals.select(:id, :status, :schedule_state,
      :submitted_by_id, :decided_by_id, :decided_at).order(id: :desc).to_a
    @review_warning = BroadcastApproval.review_warnings(@history, @workspace.id).first unless @dispatch
    if @broadcast_status == "scheduled"
      @scheduled_approval_id = @history.find { |item| item.status == "approved" && item.schedule_state == "scheduled" }&.id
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
    scheduled = nil
    result = @broadcast.with_lock do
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
      # The schedule may have been registered or replaced in another tab.
      scheduled = @broadcast.broadcast_approvals.where(status: "approved", schedule_state: "scheduled").pick(:id)
      confirmed = request.request_parameters["cancel_schedule"]
      next @broadcast.update!(attrs) unless scheduled || confirmed

      preserve_form_values(attrs) if scheduled
      @broadcast.assign_attributes(attrs)
      next :stale if @broadcast.changed? && confirmed != scheduled&.to_s

      @broadcast.save!
      :cancelled if scheduled && @broadcast.broadcast_approvals.exists?(id: scheduled, status: "superseded")
    end
    if result == :stale
      flash.now[:alert] = t("broadcast_error.schedule_changed")
      show
      return render :show, status: :conflict
    end
    flash[:cancelled_schedule] = scheduled if result == :cancelled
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

  # Browsers submit CRLF and the time field displays whole seconds. Preserve
  # the approved bytes and exact timestamp when the displayed values match.
  def preserve_form_values(attrs)
    body = attrs[:body_markdown]
    attrs.delete(:body_markdown) if body.is_a?(String) && body.gsub(/\r\n?/, "\n") == @broadcast.body_markdown&.gsub(/\r\n?/, "\n")
    attrs.delete(:scheduled_at) if attrs[:scheduled_at] && attrs[:scheduled_at] == @broadcast.scheduled_at&.change(usec: 0)
  end

  def load_broadcast
    @broadcast = @workspace.broadcasts.find(params[:id])
  end

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end
end
