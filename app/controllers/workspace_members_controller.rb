# frozen_string_literal: true

class WorkspaceMembersController < ApplicationController
  before_action :require_workspace_member
  around_action :use_member_language
  before_action :authorize_list

  def index
    members = @workspace.memberships.includes(:user).order(id: :desc)
    members = members.where(id: ...@before) if @before
    @members = members.limit(26).to_a
    @more = @members.size > 25
    @members.pop if @more
  end

  def update
    return head :forbidden unless @operator

    # Never take a password, confirmation or decision from a bookmarked URL.
    body = request.request_parameters
    choices = { "0" => false, "1" => true }
    member = WorkspaceReviewAccess.change!(session_id: current_session.id, workspace_id: @workspace.id,
      membership_id: params[:id], password: body["password"],
      expected: choices[body["expected"]], grant: choices[body["grant"]])
    redirect_to workspace_members_path(@workspace, before: @before, anchor: "member-#{member.id}"),
      notice: t(member.approver? ? "workspace_members.granted" : "workspace_members.removed"), status: :see_other
  rescue WorkspaceReviewAccess::Forbidden
    render plain: t("workspace_members.forbidden"), status: :forbidden
  rescue WorkspaceReviewAccess::VerificationFailed
    @retry_member = params[:id]
    show_error(:verification_failed, :unprocessable_content)
  rescue WorkspaceReviewAccess::Conflict
    show_error(:conflict, :conflict)
  end

  private

  def authorize_list
    no_store
    @operator = current_user.instance_operator?
    return head :forbidden unless @operator || current_membership.role == "admin"

    @recovering = ENV["RELAYMILL_RESTORE_REVIEW"] == "1"
    if params.key?(:before)
      @before = Integer(params[:before].to_s, 10, exception: false)
      head :bad_request unless @before&.between?(1, 2**63 - 1)
    end
  end

  def show_error(message, status)
    flash.now[:alert] = t("workspace_members.#{message}")
    index
    render :index, status: status
  end
end
