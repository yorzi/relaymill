class SessionsController < ApplicationController
  skip_before_action :require_authentication, only: %i[new create]

  def new
  end

  def create
    user = User.authenticate_by(email_address: params[:email_address].to_s, password: params[:password].to_s)
    if user
      destination = params[:return_to].to_s.delete_suffix("/") == "/admin" ? "/admin" : destination_after_login
      start_session(user)
      redirect_to destination || root_path, status: :see_other
    else
      flash.now[:alert] = "Email or password is incorrect."
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    current_session.destroy!
    reset_session
    redirect_to new_session_path, status: :see_other
  end
end
