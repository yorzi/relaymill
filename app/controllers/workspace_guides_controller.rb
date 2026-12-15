class WorkspaceGuidesController < ApplicationController
  before_action :require_workspace_member

  def show
    no_store
    @paused = Broadcasts.dispatch_paused?
    @scheduled = BroadcastApproval.joins(:broadcast).where(broadcasts: { workspace_id: @workspace.id },
      schedule_state: "scheduled", status: "approved").order(id: :desc)
    if params.key?(:before)
      before = Integer(params[:before].to_s, 10, exception: false)
      return head :bad_request unless before&.between?(1, 2**63 - 1)

      @scheduled = @scheduled.where(broadcast_approvals: { id: ...before })
    end
    @scheduled = @scheduled.limit(11).pluck(:id, :broadcast_id, "broadcasts.scheduled_at")
    @more = @scheduled.size > 10
    @scheduled.pop if @more

    language = params[:locale].in?(%w[en zh-CN]) ? params[:locale] : current_user.locale
    I18n.with_locale(language) { render :show }
  end
end
