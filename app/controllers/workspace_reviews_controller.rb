class WorkspaceReviewsController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language

  def index
    no_store
    @kind = params.fetch(:kind, "broadcasts")
    @view = params.fetch(:view, "pending")
    return head :bad_request unless %w[broadcasts sequences].include?(@kind) && %w[pending history].include?(@view)

    broadcasts = BroadcastApproval.joins(:broadcast).where(broadcasts: { workspace_id: @workspace.id })
    sequences = SequenceVersion.joins(:sequence).where(workspace_id: @workspace.id)
    @pending = { broadcasts: broadcasts.where(status: "pending").count, sequences: sequences.where(status: "pending").count }
    @needs_reviewer = current_membership.role == "admin" && !@workspace.memberships.exists?(approver: true)

    # Fetch only list metadata. The version-specific review page checks the submitted content again.
    rows = if @kind == "broadcasts"
      broadcasts.select(:id, :broadcast_id, :status, :created_at, "broadcasts.name AS item_name")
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
  end

  private

  def use_member_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end
end
