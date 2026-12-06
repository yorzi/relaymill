class OperatorSessionsController < ApplicationController
  def new
    head :not_found unless AdminContext.test_token
  end

  def create
    token = AdminContext.test_token
    return head :unauthorized unless token && ActiveSupport::SecurityUtils.secure_compare(params[:passphrase].to_s, token)

    reset_session
    session[:operator_version] = Digest::SHA256.hexdigest(token)
    redirect_to "/admin", status: :see_other
  end
end
