class ModelSettingsController < ApplicationController
  before_action :require_workspace_admin
  before_action :no_store
  around_action :use_member_language
  before_action :load_presets, only: %i[index check]

  def index
    if (feedback = flash[:model_feedback]) && feedback["workspace"] == @workspace.id
      @provider = feedback["provider"]
      @message = t("model_settings.#{feedback.fetch("action")}", name: LlmSetting::PROVIDERS.fetch(@provider))
    end
  end

  def update
    input = params.expect(setting: %i[model api_key])
    @workspace.configure_model!(provider: params[:id], model: input[:model], api_key: input[:api_key])
    return_to_provider("saved")
  rescue ActiveRecord::RecordInvalid
    show_error(t("model_settings.invalid"), :unprocessable_content)
  rescue ActiveRecord::Encryption::Errors::Base
    show_error(t("model_checks.credential_error"), :service_unavailable)
  end

  def select
    @workspace.select_model!(params[:id])
    return_to_provider("selected")
  end

  def check
    preset = @presets[params[:id]] || raise(ActiveRecord::RecordNotFound)
    @provider = preset.provider
    result = ModelConnectionCheck.call(preset)
    @problem = result != :available
    @message = I18n.t!("model_checks.#{result}")
    @checked_model = preset.model
    respond_to do |format|
      format.html { render :index }
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.update_all(".model-feedback", ""),
          turbo_stream.update("#{@provider}-feedback", partial: "model_settings/feedback")
        ]
      end
    end
  end

  private

  def load_presets
    @presets = @workspace.llm_settings.index_by(&:provider)
  end

  def return_to_provider(action)
    redirect_to workspace_model_settings_path(@workspace, anchor: "model-#{params[:id]}"), status: :see_other,
      flash: { model_feedback: { "workspace" => @workspace.id, "provider" => params[:id], "action" => action } }
  end

  def show_error(message, status)
    if LlmSetting::PROVIDERS.key?(params[:id])
      @provider = params[:id]
      @problem = true
      @message = message
    else
      flash.now[:alert] = message
    end
    load_presets
    render :index, status: status
  end
end
