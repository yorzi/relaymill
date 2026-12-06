class SesChannelsController < ApplicationController
  before_action :require_workspace_admin

  def show
    @account = @workspace.channel_accounts.find_by(provider: "aws_ses")
  end

  def update
    input = params.expect(channel: %i[region from_address access_key_id secret_access_key])
    @workspace.configure_ses!(access_key_id: input[:access_key_id], secret_access_key: input[:secret_access_key],
      region: input[:region], from_address: input[:from_address])
    redirect_to workspace_ses_channel_path(@workspace), status: :see_other, notice: "Email channel saved."
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = "Check the region, sender address and credential pair."
    show
    render :show, status: :unprocessable_content
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end
end
