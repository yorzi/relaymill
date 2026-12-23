# frozen_string_literal: true

class WorkspaceJoinsController < ApplicationController
  include EntryLanguage
  skip_before_action :require_authentication

  def new
  end

  def create
    body = request.request_parameters
    if current_user
      return head :conflict unless body["mode"] == "existing"

      member = WorkspaceInvitation.redeem!(token: body["invite_code"], session_id: current_session.id)
    else
      return head :conflict unless body["mode"] == "register"
      return invalid_account unless body["password"].is_a?(String)

      member = WorkspaceInvitation.redeem!(token: body["invite_code"], email_address: body["email_address"]) do |email|
        User.create!(email_address: email, password: body["password"], locale: I18n.locale.to_s)
      end
      start_session(member.user)
    end
    redirect_to root_path, notice: t("invitations.joined",
      workspace: member.workspace.name, role: t("workspace_members.roles.#{member.role}")), status: :see_other
  rescue WorkspaceInvitation::Unavailable, WorkspaceInvitation::Forbidden
    @entry_error = t("invitations.unavailable")
    render :new, status: :unprocessable_content
  rescue ActiveRecord::RecordInvalid
    invalid_account
  end

  private

  def invalid_account
    @entry_error = t("entry.invalid_account")
    render :new, status: :unprocessable_content
  end
end
