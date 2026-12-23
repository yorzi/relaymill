class BroadcastPreviewsController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  before_action :load_broadcast
  around_action :use_operator_language

  def show
    @can_test = %w[admin editor].include?(current_membership.role)
    @navigation = params.permit(:identity_id, :after).to_h.symbolize_keys
    @test_mode = params[:copy] == "test"
    if @test_mode
      return head :forbidden unless @can_test

      @test_copy = Broadcasts::TestCopy.new(@broadcast, current_user)
      @message = @test_copy.message
    else
      load_identities
      @message = Broadcasts::EmailMessage.render(@broadcast, @identity) if @identity
    end
  rescue Broadcasts::ContactText::Invalid => error
    @render_error = error.message
    render :show, status: :unprocessable_content
  end

  def test_email
    return head :forbidden unless %w[admin editor].include?(current_membership.role)
    if Broadcasts.dispatch_paused?
      return redirect_to(preview_path, status: :see_other, notice: t("channel_tests.paused"))
    end

    copy = Broadcasts::TestCopy.new(@broadcast, current_user)
    outcome = copy.deliver(revision: params[:revision])
    if %i[changed incomplete].include?(outcome)
      alert = outcome == :incomplete ? copy.incomplete_message : t("mail_preview.changed")
      redirect_to preview_path, status: :see_other, alert: alert
    else
      redirect_to preview_path, status: :see_other, notice: t("channel_tests.#{outcome}")
    end
  rescue Broadcasts::ContactText::Invalid => error
    redirect_to preview_path, status: :see_other, alert: error.message
  end

  private

  def use_operator_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end

  def load_broadcast
    @broadcast = @workspace.broadcasts.find(params[:broadcast_id])
  end

  def load_identities
    identities = ChannelIdentity.where(workspace: @workspace, channel_type: "email").includes(:contact)
    @identity = identities.find(params[:identity_id]) if params[:identity_id].present?
    page = identities.order(:id)
    page = page.where("id > ?", params[:after].to_i) if params[:after].present?
    @identities = page.limit(9).to_a
    @more = @identities.size > 8
    @identities.pop if @more
    @identity ||= @identities.first
  end

  def preview_path
    options = params.permit(:identity_id, :after, :part).to_h.symbolize_keys
    options[:copy] = "test" if params[:copy] == "test" || !Broadcasts.dispatch_paused?
    workspace_broadcast_preview_path(@workspace, @broadcast, **options)
  end
end
