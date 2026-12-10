class BroadcastPreviewsController < ApplicationController
  before_action :require_workspace_member
  before_action :load_broadcast

  def show
    identities = ChannelIdentity.where(workspace: @workspace, channel_type: "email").includes(:contact)
    @identity = identities.find(params[:identity_id]) if params[:identity_id].present?
    page = identities.order(:id)
    page = page.where("id > ?", params[:after].to_i) if params[:after].present?
    @identities = page.limit(9).to_a
    @more = @identities.size > 8
    @identities.pop if @more
    @identity ||= @identities.first
    return unless @identity

    @message = Broadcasts::EmailMessage.render(@broadcast, @identity)
  rescue Broadcasts::ContactText::Invalid => error
    @render_error = error.message
    render :show, status: :unprocessable_content
  end

  def test_email
    return head :forbidden unless %w[admin editor].include?(current_membership.role)
    unless @broadcast.channel_account && @broadcast.subject.present? && @broadcast.body_markdown.present?
      return redirect_to(preview_path, status: :see_other, alert: "Save a sender, subject and message before sending a test.")
    end

    reader = Contact.new(name: "Test reader", locale: current_user.locale)
    identity = reader.build_identity(channel_type: "email", address: current_user.email_address)
    message = Broadcasts::EmailMessage.render(@broadcast, identity)
    account = @broadcast.channel_account
    outcome = RelayMill::Senders::Registry.fetch(account.provider).test_message(account: account, user: current_user,
      subject: "[Test] #{message.subject}", text: message.text, html: message.html)
    redirect_to preview_path, status: :see_other,
      notice: I18n.t!("channel_tests.#{outcome}", locale: current_user.locale)
  rescue Broadcasts::ContactText::Invalid => error
    redirect_to preview_path, status: :see_other, alert: error.message
  end

  private

  def load_broadcast
    @broadcast = @workspace.broadcasts.find(params[:broadcast_id])
  end

  def preview_path
    workspace_broadcast_preview_path(@workspace, @broadcast, **params.permit(:identity_id, :after, :part).to_h.symbolize_keys)
  end
end
