class WorkspacesController < ApplicationController
  def show
    no_store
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
    flash.now[:alert] = "Enter a workspace name."
    render :show, status: :unprocessable_content
  end

  def select
    session[:workspace_id] = current_user.workspaces.find(params[:id]).id
    redirect_to root_path, status: :see_other
  end
end
