class RegistrationsController < ApplicationController
  skip_before_action :require_authentication

  def new
  end

  def create
    unless RegistrationGate.open_for?(params[:invite_code].to_s)
      flash.now[:alert] = "A valid invitation is required."
      return render :new, status: :unprocessable_content
    end

    user = User.create!(params.permit(:email_address, :password))
    start_session(user)
    redirect_to root_path, status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    flash.now[:alert] = "Check the email address and use a password of at least 12 characters."
    render :new, status: :unprocessable_content
  end
end
