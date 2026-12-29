class WorkspaceGuidesController < ApplicationController
  before_action :require_workspace_member

  def show
    no_store
    @paused = Broadcasts.dispatch_paused?
    @pages = {}
    %i[before deliveries_before steps_before].each do |key|
      next unless params.key?(key)

      cursor = Integer(params[key].to_s, 10, exception: false)
      return head :bad_request unless cursor&.between?(1, 2**63 - 1)

      @pages[key] = cursor
    end

    schedules = saved_schedules
    @more = schedules.size > 10
    schedules.pop if @more
    @separate_reviewer = RelayMill::Reviews.separate_reviewer?(@workspace.id)
    @review_warnings = BroadcastApproval.review_warnings(schedules, @workspace.id, separate: @separate_reviewer)
    time_type = Broadcast.type_for_attribute("scheduled_at")
    @scheduled = schedules.map { |row| [ row.id, row.broadcast_id, time_type.deserialize(row.scheduled_at) ] }
    if @paused
      @started = outstanding_broadcasts
      @older_reports = @started.size > 10
      @started.pop if @older_reports
      @steps = outstanding_steps
      @older_steps = @steps.size > 10
      @steps.pop if @older_steps
    end

    language = params[:locale].in?(%w[en zh-CN]) ? params[:locale] : current_user.locale
    @channels = RelayMill::Channels::Campaigns.recovery_reviews(current_membership, language) if @paused
    I18n.with_locale(language) { render :show }
  end

  private

  def saved_schedules
    scope = BroadcastApproval.joins(:broadcast).where(broadcasts: { workspace_id: @workspace.id },
      schedule_state: "scheduled", status: "approved").order(id: :desc)
    scope = scope.where(broadcast_approvals: { id: ...@pages[:before] }) if @pages[:before]
    scope.limit(11).select(:id, :broadcast_id, :status, :submitted_by_id, :decided_by_id, :decided_at,
      "broadcasts.scheduled_at").to_a
  end

  # An enrollment can stop while an earlier attempt is still unconfirmed.
  # Keep the exact version and entry so older steps stay reachable.
  def outstanding_steps
    scope = Delivery.joins(:sequence_enrollment, :sequence_step)
      .where(workspace_id: @workspace.id, marketing: true, status: %w[claiming unknown])
    scope = scope.where(id: ...@pages[:steps_before]) if @pages[:steps_before]
    scope.order(id: :desc).limit(11).pluck(:id, :sequence_version_id, :sequence_enrollment_id, :status,
      "sequence_enrollments.sequence_id", "sequence_enrollments.status", "sequence_steps.position")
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
