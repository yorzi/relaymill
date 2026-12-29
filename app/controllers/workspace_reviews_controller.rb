class WorkspaceReviewsController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language

  def index
    no_store
    @kind = params.fetch(:kind, "broadcasts")
    @view = params.fetch(:view, "pending")
    return head :bad_request unless %w[broadcasts sequences].include?(@kind) && %w[pending history].include?(@view)

    @inactive_only = params[:inactive] == "1"
    history = @kind == "broadcasts" && @view == "history"
    return head :bad_request if params.key?(:inactive) && !(history && @inactive_only)

    summary = WorkspaceReviewSummary.new(current_membership, current_user.locale)
    broadcasts = summary.broadcasts
    sequences = summary.sequences
    @pending = summary.pending
    @channels = summary.channels
    @needs_reviewer = current_membership.role == "admin" && !@workspace.memberships.exists?(approver: true)

    separate = @kind == "broadcasts" && RelayMill::Reviews.separate_reviewer?(@workspace.id)
    @separate_pending = separate && !history
    if history
      inactive = BroadcastApproval.inactive_schedules(@workspace.id, separate:)
      broadcasts = inactive if @inactive_only
    end

    # Fetch only list metadata. The version-specific review page checks the submitted content again.
    rows = if @kind == "broadcasts"
      broadcasts.select(:id, :broadcast_id, :status, :schedule_state, :created_at,
        :submitted_by_id, :decided_by_id, :decided_at, "broadcasts.name AS item_name")
    else
      sequences.select(:id, :sequence_id, :revision, :status, :created_at, :ends_at, "sequences.name AS item_name")
    end
    rows = @view == "pending" ? rows.where(status: "pending") : rows.where.not(status: "pending")
    if params.key?(:before)
      before = Integer(params[:before].to_s, 10, exception: false)
      return head :bad_request unless before&.between?(1, 2**63 - 1)

      rows = rows.where(id: ...before)
    end
    @requests = rows.order(id: :desc).limit(21).to_a
    @more = @requests.size > 20
    @requests.pop if @more
    @review_warnings = BroadcastApproval.review_warnings(@requests, @workspace.id, separate:) if history
    @inactive_ids = inactive.where(id: @requests.map(&:id)).ids if history && !@inactive_only
  end
end
