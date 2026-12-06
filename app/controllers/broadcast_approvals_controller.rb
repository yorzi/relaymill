class BroadcastApprovalsController < ApplicationController
  before_action :require_workspace_member
  before_action :load_broadcast
  before_action :load_approval, except: :create
  rescue_from BroadcastApproval::Forbidden, with: -> { head :forbidden }

  def show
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

  private

  def load_broadcast
    @broadcast = @workspace.broadcasts.find(params[:broadcast_id])
  end

  def load_approval
    @approval = @broadcast.broadcast_approvals.find(params[:id])
  end

  def decide(decision)
    if @approval.decide!(current_user, decision) == :conflict
      @approval.reload
      flash.now[:alert] = "This request is no longer pending. Review the current submission."
      render :show, status: :conflict
    else
      redirect_to workspace_broadcast_approval_path(@workspace, @broadcast, @approval), status: :see_other
    end
  end
end
