class BroadcastApprovalsController < ApplicationController
  before_action :require_workspace_member
  before_action :load_broadcast
  before_action :load_approval, except: :create
  rescue_from BroadcastApproval::Forbidden, with: -> { head :forbidden }

  def show
    if @approval.schedule_state
      no_store
      return render partial: "delivery_report" if request.headers["X-RelayMill-Report"] == "refresh"
    end
    if @approval.status == "pending" && current_membership.approver?
      no_store
      @preview = @approval.pending_message
    end
  end

  def create
    approval = BroadcastApproval.submit!(@broadcast, current_user)
    redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, approval), status: :see_other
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
    result = Broadcasts::Schedule.new(@approval).register!(current_user)
    if result == :ok
      redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval), status: :see_other
    else
      flash.now[:alert] = "Scheduling requires a current approval with a UTC schedule."
      render :show, status: :conflict
    end
  end

  def eligibility
    @checks = @approval.check_frozen_recipients!
    if @checks
      render :show
    else
      flash.now[:alert] = "A current approved request is required for a recipient check."
      render :show, status: :conflict
    end
  end

  def retry_delivery
    raise BroadcastApproval::Forbidden unless current_membership.can_retry_delivery?
    return head :unprocessable_content unless params[:confirm] == "1"

    delivery = @broadcast.deliveries.find_by!(id: params.expect(:delivery_id), broadcast_approval: @approval)
    attempt = Broadcasts::SubmitDelivery.retry_failed(delivery, attempt_id: params.expect(:attempt_id), user: current_user)
    message = if attempt
      "One new attempt recorded for contact ##{delivery.contact_id}. Review the result below."
    else
      "No new attempt. Check sending status, approval, permission and recent results."
    end
    redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval,
      after: delivery.id - 1, anchor: "delivery-report"), status: :see_other, flash: { retry_result: message }
  end

  private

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
      flash.now[:alert] = "This request no longer accepts that decision. Review the current submission."
      render :show, status: :conflict
    else
      redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval), status: :see_other
    end
  end
end
