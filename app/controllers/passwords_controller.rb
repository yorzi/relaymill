class PasswordsController < ApplicationController
  skip_before_action :require_authentication
  before_action :require_recovery

  def new
  end

  def create
    user = User.find_by(email_address: params[:email_address].to_s)
    if user
      PasswordRecoveryJob.perform_later(user.id, user.updated_at.utc.iso8601(6), Time.current.to_i)
    end
    redirect_to edit_password_path, status: :see_other
  rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
    redirect_to edit_password_path, status: :see_other
  end

  def edit
  end

  def update
    password = params[:password].to_s
    unless password.present? && password == params[:password_confirmation] && password.length >= 12 && password.bytesize <= 72
      return retry_form("Enter matching passwords of at least 12 characters and at most 72 bytes.")
    end

    user = User.transaction do
      account = User.find_by_password_reset_token(params[:token].to_s.strip)
      next unless account

      account.update!(password: password)
      account.sessions.delete_all
      account
    end
    return retry_form("This code is invalid or has expired. Request a new code.") unless user

    reset_session
    redirect_to new_session_path, status: :see_other, flash: { password_changed: true }
  end

  private

  def require_recovery
    no_store
    head :not_found unless RelayMill::Senders::SmtpSettings.for_password_recovery
  end

  def retry_form(message)
    flash.now[:alert] = message
    render :edit, status: :unprocessable_content
  end
end
