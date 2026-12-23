class BroadcastApprovalsController < ApplicationController
  helper_method :approval_scope
  before_action :require_workspace_member
  around_action :use_member_language
  before_action :load_broadcast
  before_action :load_approval, except: :create
  rescue_from BroadcastApproval::Forbidden, with: -> { head :forbidden }

  def show
    no_store
    if @approval.schedule_state
      return render partial: "delivery_report" if request.headers["X-RelayMill-Report"] == "refresh"
    end
    if params.key?(:recipients_page)
      page = WorkspaceLink.read(request)&.filters&.fetch("recipients_page", nil)
      return head :bad_request unless page && page.to_i <= approval_scope.pages

      @recipients_page = page.to_i
    end
    if @approval.status == "pending" && current_membership.approver?
      @preview = @approval.pending_message
    end
  end

  def create
    approval = BroadcastApproval.submit!(@broadcast, current_user)
    redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, approval), status: :see_other
  rescue BroadcastApproval::InvalidSubject => error
    redirect_to workspace_broadcast_path(@workspace, @broadcast), status: :see_other,
      flash: { subject_issue: [ @workspace.id, @broadcast.id, error.contact_id ] }
  rescue BroadcastApproval::InvalidSubmission, Broadcast::InvalidRecipient => error
    redirect_to workspace_broadcast_path(@workspace, @broadcast), alert: error.message, status: :see_other
  end

  def approve
    decide("approved")
  end

  def reject
    decide("rejected")
  end

  def revoke
    render_decision(@approval.revoke!(current_user))
  end

  def schedule
    no_store
    result = Broadcasts::Schedule.new(@approval).register!(current_user) do |checks|
      @approval.intent["segment_id"].present? || confirmed_recipients?(checks)
    end
    if result == :review
      render :confirm_schedule, status: @changed_review ? :conflict : :ok
    elsif result == :ok
      redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval), status: :see_other
    else
      flash.now[:alert] = t("broadcast_error.schedule")
      render :show, status: :conflict
    end
  end

  def eligibility
    @checks = @approval.check_frozen_recipients!
    if @checks
      render :show
    else
      flash.now[:alert] = t("broadcast_error.check")
      render :show, status: :conflict
    end
  end

  def retry_delivery
    raise BroadcastApproval::Forbidden unless current_membership.can_retry_delivery?
    return head :unprocessable_content unless params[:confirm] == "1"

    delivery = @broadcast.deliveries.find_by!(id: params.expect(:delivery_id), broadcast_approval: @approval)
    attempt = Broadcasts::SubmitDelivery.retry_failed(delivery, attempt_id: params.expect(:attempt_id), user: current_user)
    message = if attempt
      t("delivery.retried", id: delivery.contact_id)
    else
      t("delivery.no_retry")
    end
    redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval,
      after: delivery.id - 1, anchor: "delivery-report"), status: :see_other, flash: { retry_result: message }
  end

  private

  def approval_scope
    @approval_scope ||= Broadcasts::ApprovalScope.new(@approval)
  end

  def confirmed_recipients?(checks)
    # The approval digest binds identities and their order. Include each
    # current outcome so even a swap with identical totals requires review.
    @review_digest = Broadcasts::Intent.digest([ current_membership.id.to_s, @approval.id.to_s,
      @approval.intent_digest, checks.map { |row| row.fetch(:status).to_s } ])
    previous = session.delete(:broadcast_review)
    if params[:confirm_all_contacts] == "1" && previous == @review_digest && params[:review_digest] == @review_digest
      return true
    end

    @changed_review = params.key?(:confirm_all_contacts) || params.key?(:review_digest)
    @eligible = checks.count { |row| row[:status] == :permission_recorded }
    session[:broadcast_review] = @review_digest
    false
  end

  def load_broadcast
    @broadcast = @workspace.broadcasts.find(params[:broadcast_id])
  end

  def load_approval
    @approval = @broadcast.broadcast_approvals.find(params[:id])
  end

  def decide(decision)
    render_decision(@approval.decide!(current_user, decision))
  end

  def render_decision(result)
    if result == :conflict
      @approval.reload
      flash.now[:alert] = t("broadcast_error.conflict")
      render :show, status: :conflict
    else
      redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval), status: :see_other
    end
  end
end
