module EmailChannelPage
  extend ActiveSupport::Concern

  included do
    before_action :require_workspace_admin
    around_action :use_member_language
    before_action :no_store
  end

  private

  def load_channel_page
    @account = @workspace.channel_accounts.find_by(provider: "aws_ses")
    @smtp_settings = RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id)
    @smtp_account = @workspace.channel_accounts.find_by(provider: "smtp")
    @smtp_active = @smtp_settings&.matches?(@smtp_account) if @smtp_account
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  def with_reviewed_sender(provider)
    account = @workspace.channel_accounts.find_by!(provider: provider)
    revision = account.updated_at.utc.iso8601(6)
    unless params[:channel_revision] == revision
      load_channel_page
      return if performed?

      flash.now[:alert] = t("email_channel.stale")
      return render "ses_channels/show", status: :conflict
    end

    # Use the record we compared. A later edit must not change the sender
    # for this request or make its outcome look like a test of the new one.
    message = yield account
    redirect_to workspace_ses_channel_path(@workspace, anchor: ("smtp" if account.smtp?)), status: :see_other,
      flash: { sender_result: { workspace: @workspace.id, provider: provider, revision: revision, message: message } }
  end
end
