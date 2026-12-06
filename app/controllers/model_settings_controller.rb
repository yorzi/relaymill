class ModelSettingsController < ApplicationController
  before_action :require_workspace_admin

  def index
    @presets = @workspace.llm_settings.index_by(&:provider)
  end

  def update
    input = params.expect(setting: %i[model api_key])
    @workspace.configure_model!(provider: params[:id], model: input[:model], api_key: input[:api_key])
    redirect_to workspace_model_settings_path(@workspace), status: :see_other, notice: "Model settings saved."
  rescue ActiveRecord::RecordInvalid
    show_error("Enter a supported provider, a model ID and a valid API key.", :unprocessable_content)
  rescue ActiveRecord::Encryption::Errors::Base
    show_error("Check the instance encryption configuration.", :service_unavailable)
  end

  def select
    @workspace.select_model!(params[:id])
    redirect_to workspace_model_settings_path(@workspace), status: :see_other
  end

  def check
    preset = @workspace.llm_settings.find_by!(provider: params[:id])
    @diagnostic = I18n.t!("model_checks.#{ModelConnectionCheck.call(preset)}", locale: current_user.locale)
    index
    render :index
  end

  private

  def require_workspace_admin
    return head :not_found unless current_membership && current_membership.workspace_id.to_s == params[:workspace_id]
    return head :forbidden unless current_membership.role == "admin"

    @workspace = current_membership.workspace
  end

  def show_error(message, status)
    flash.now[:alert] = message
    index
    render :index, status: status
  end
end
