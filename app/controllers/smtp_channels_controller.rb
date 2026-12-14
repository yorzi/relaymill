class SmtpChannelsController < ApplicationController
  before_action :require_workspace_admin

  def update
    settings = RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id)
    return head :conflict unless settings && params[:from_address] == settings.from_address && params[:reply_to].to_s == settings.reply_to.to_s

    settings.activate!(@workspace)
    finish(:smtp_saved)
  rescue ActiveRecord::Encryption::Errors::Base
    finish(:configuration)
  end

  def test_email
    account = @workspace.channel_accounts.find_by!(provider: "smtp")
    finish(RelayMill::Senders::Registry.fetch(:smtp).setup_test(account: account, user: current_user))
  end

  private

  def finish(result)
    redirect_to workspace_ses_channel_path(@workspace, anchor: "smtp"), status: :see_other,
      flash: { smtp_notice: I18n.t!("channel_tests.#{result}", locale: current_user.locale) }
  end
end
