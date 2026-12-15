class BootstrapsController < ApplicationController
  include EntryLanguage

  skip_before_action :require_authentication

  def new
    head :not_found if InstanceBootstrap.exists?(id: 1, token_digest: nil)
  end

  def create
    user = InstanceBootstrap.claim!(token: params[:token].to_s, email_address: params[:email_address],
      password: params[:password], workspace_name: params[:workspace_name], locale: I18n.locale.to_s)
    destination = destination_after_login
    start_session(user)
    redirect_to destination || root_path, status: :see_other
  rescue InstanceBootstrap::Unavailable
    head :not_found
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    @entry_error = t("entry.invalid_setup")
    render :new, status: :unprocessable_content
  end
end
