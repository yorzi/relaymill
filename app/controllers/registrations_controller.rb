class RegistrationsController < ApplicationController
  include EntryLanguage

  skip_before_action :require_authentication

  def new
  end

  def create
    unless RegistrationGate.open_for?(params[:invite_code].to_s)
      @entry_error = t("entry.invalid_invitation")
      return render :new, status: :unprocessable_content
    end

    user = User.create!(params.permit(:email_address, :password).merge(locale: I18n.locale.to_s))
    start_session(user)
    redirect_to root_path, status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    @entry_error = t("entry.invalid_account")
    render :new, status: :unprocessable_content
  end
end
