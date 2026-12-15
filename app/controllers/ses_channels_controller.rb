class SesChannelsController < ApplicationController
  include EmailChannelPage

  def show
    load_channel_page
    return if performed?

    result = flash[:sender_result]
    if result && result["workspace"] == @workspace.id
      smtp = result["provider"] == "smtp"
      account = smtp ? @smtp_account : @account
      message = result.fetch("message")
      message = t("email_channel.previous", message: message) unless result["revision"] == account&.updated_at&.utc&.iso8601(6)
      flash.now[smtp ? :smtp_notice : :notice] = message
    end
  end

  def preflight
    return head :forbidden unless current_user.instance_operator?

    load_channel_page
    return if performed?
    return head :not_found unless @account

    @ses_report = RelayMill::Senders::Registry.fetch(:aws_ses).preflight(account: @account, revision: params[:channel_revision])
    render :show, status: @ses_report == :stale ? :conflict : :ok
  end

  def account_status
    with_reviewed_sender("aws_ses") do |account|
      result = RelayMill::Senders::Registry.fetch(:aws_ses).account_status(account: account)
      t("ses_status.#{result}")
    end
  end

  def test_email
    with_reviewed_sender("aws_ses") do |account|
      result = RelayMill::Senders::Registry.fetch(:aws_ses).setup_test(account: account, user: current_user)
      t("channel_tests.#{result}")
    end
  end

  def update
    input = params.expect(channel: %i[region from_address access_key_id secret_access_key])
    @workspace.configure_ses!(access_key_id: input[:access_key_id], secret_access_key: input[:secret_access_key],
      region: input[:region], from_address: input[:from_address])
    redirect_to workspace_ses_channel_path(@workspace), status: :see_other, notice: t("email_channel.saved")
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = t("email_channel.invalid")
    load_channel_page
    render :show, status: :unprocessable_content unless performed?
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end
end
