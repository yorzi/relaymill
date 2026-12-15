class SessionsController < ApplicationController
  include EntryLanguage

  skip_before_action :require_authentication, only: %i[new create]
  helper_method :admin_return_path

  def new
  end

  def create
    user = User.authenticate_by(email_address: params[:email_address].to_s, password: params[:password].to_s)
    if user
      destination = admin_return_path || destination_after_login
      start_session(user)
      redirect_to destination || root_path, status: :see_other
    else
      @entry_error = t("entry.invalid_login")
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    current_session.destroy!
    reset_session
    redirect_to new_session_path, status: :see_other
  end

  private

  def admin_return_path
    "/admin" if params[:return_to].to_s.delete_suffix("/") == "/admin"
  end
end
