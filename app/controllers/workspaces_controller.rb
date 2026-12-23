class WorkspacesController < ApplicationController
  around_action :use_account_language

  def show
    @inactive_count = BroadcastApproval.inactive_schedules(current_membership.workspace_id).count if current_membership
  end

  def language
    return head :bad_request unless %w[en zh-CN].include?(params[:locale])

    current_user.update!(locale: params[:locale])
    redirect_to root_path, status: :see_other
  end

  def create
    workspace = Workspace.transaction do
      created = Workspace.create!(name: params[:name])
      created.memberships.create!(user: current_user, role: "admin")
      created
    end
    session[:workspace_id] = workspace.id
    redirect_to root_path, status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = t("workspace_home.invalid_name")
    show
    render :show, status: :unprocessable_content
  end

  def select
    session[:workspace_id] = current_user.workspaces.find(params[:id]).id
    redirect_to root_path, status: :see_other
  end

  private

  def use_account_language(&action)
    no_store
    I18n.with_locale(current_user.locale, &action)
  end
end
