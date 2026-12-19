class WorkspaceGuidesController < ApplicationController
  before_action :require_workspace_member

  def show
    no_store
    @paused = Broadcasts.dispatch_paused?
    @pages = {}
    %i[before deliveries_before].each do |key|
      next unless params.key?(key)

      cursor = Integer(params[key].to_s, 10, exception: false)
      return head :bad_request unless cursor&.between?(1, 2**63 - 1)

      @pages[key] = cursor
    end

    @scheduled = waiting_schedules
    @more = @scheduled.size > 10
    @scheduled.pop if @more
    if @paused
      @started = outstanding_broadcasts
      @older_reports = @started.size > 10
      @started.pop if @older_reports
    end

    language = params[:locale].in?(%w[en zh-CN]) ? params[:locale] : current_user.locale
    I18n.with_locale(language) { render :show }
  end

  private

  def waiting_schedules
    scope = BroadcastApproval.joins(:broadcast).where(broadcasts: { workspace_id: @workspace.id },
      schedule_state: "scheduled", status: "approved").order(id: :desc)
    scope = scope.where(broadcast_approvals: { id: ...@pages[:before] }) if @pages[:before]
    scope.limit(11).pluck(:id, :broadcast_id, "broadcasts.scheduled_at")
  end

  # One row per approval, including both filters on the page boundary.
  # A late receipt can settle an unknown attempt without changing its response.
  def outstanding_broadcasts
    scope = Delivery.where(workspace_id: @workspace.id, marketing: true, status: %w[claiming unknown])
      .where.not(broadcast_id: nil)
    scope = scope.where(broadcast_approval_id: ...@pages[:deliveries_before]) if @pages[:deliveries_before]
    scope.group(:broadcast_approval_id, :broadcast_id).order(broadcast_approval_id: :desc).limit(11)
      .pluck(:broadcast_approval_id, :broadcast_id, Arel.sql("COUNT(*) FILTER (WHERE status = 'claiming')"),
        Arel.sql("COUNT(*) FILTER (WHERE status = 'unknown')"))
  end
end
