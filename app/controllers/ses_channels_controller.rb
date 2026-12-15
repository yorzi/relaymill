class SesChannelsController < ApplicationController
  before_action :require_workspace_admin

  def show
    no_store
    @account = @workspace.channel_accounts.find_by(provider: "aws_ses")
    @smtp_settings = RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id)
    @smtp_account = @workspace.channel_accounts.find_by(provider: "smtp")
    @smtp_active = @smtp_settings&.matches?(@smtp_account) if @smtp_account
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  def preflight
    return head :forbidden unless current_user.instance_operator?

    show
    return if performed?
    return head :not_found unless @account

    @ses_report = RelayMill::Senders::Registry.fetch(:aws_ses).preflight(account: @account, revision: params[:channel_revision])
    render :show, status: @ses_report == :stale ? :conflict : :ok
  end

  def account_status
    account = @workspace.channel_accounts.find_by!(provider: "aws_ses")
    result = RelayMill::Senders::Registry.fetch(:aws_ses).account_status(account: account)
    redirect_to workspace_ses_channel_path(@workspace), status: :see_other,
      notice: I18n.t!("ses_status.#{result}", locale: current_user.locale)
  end

  def test_email
    account = @workspace.channel_accounts.find_by!(provider: "aws_ses")
    result = RelayMill::Senders::Registry.fetch(:aws_ses).setup_test(account: account, user: current_user)
    redirect_to workspace_ses_channel_path(@workspace), status: :see_other,
      notice: I18n.t!("channel_tests.#{result}", locale: current_user.locale)
  end

  def update
    input = params.expect(channel: %i[region from_address access_key_id secret_access_key])
    @workspace.configure_ses!(access_key_id: input[:access_key_id], secret_access_key: input[:secret_access_key],
      region: input[:region], from_address: input[:from_address])
    redirect_to workspace_ses_channel_path(@workspace), status: :see_other, notice: "Email channel saved."
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = "Check the region, sender address and credential pair."
    show
    render :show, status: :unprocessable_content unless performed?
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end
end
