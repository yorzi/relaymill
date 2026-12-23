# frozen_string_literal: true

class WorkspaceInvitationsController < ApplicationController
  before_action :require_workspace_admin
  around_action :use_member_language
  before_action :prepare_list

  def index
    pending = WorkspaceInvitation.pending.where(workspace_id: @workspace.id).order(id: :desc)
    pending = pending.where(id: ...@before) if @before
    @invitations = pending.limit(26).to_a
    @more = @invitations.length > 25
    @invitations.pop if @more
  end

  def create
    body = request.request_parameters
    raise ActiveRecord::RecordInvalid unless body["email_address"].is_a?(String) && body["role"].is_a?(String)

    @invitation, @code = WorkspaceInvitation.issue!(session_id: current_session.id, workspace_id: @workspace.id,
      email_address: body["email_address"], role: body["role"])
    render :issued, status: :created
  rescue WorkspaceInvitation::Forbidden
    head :forbidden
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = t("invitations.invalid")
    index
    render :index, status: :unprocessable_content
  end

  def destroy
    WorkspaceInvitation.revoke!(session_id: current_session.id, workspace_id: @workspace.id, invitation_id: params[:id])
    redirect_to workspace_invitations_path(@workspace, before: @before),
      notice: t("invitations.revoked"), status: :see_other
  rescue WorkspaceInvitation::Forbidden
    head :forbidden
  rescue WorkspaceInvitation::Unavailable
    flash.now[:alert] = t("invitations.changed")
    index
    render :index, status: :conflict
  end

  private

  def prepare_list
    no_store
    @recovering = ENV["RELAYMILL_RESTORE_REVIEW"] == "1"
    return unless params.key?(:before)

    @before = Integer(params[:before].to_s, 10, exception: false)
    head :bad_request unless @before&.between?(1, 2**63 - 1)
  end
end
