class BroadcastPreviewsController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  before_action :load_broadcast
  around_action :use_operator_language

  def show
    @can_test = %w[admin editor].include?(current_membership.role)
    @navigation = params.permit(:identity_id, :after, :examples).to_h.symbolize_keys
    @test_mode = params[:copy] == "test"
    if @test_mode
      return head :forbidden unless @can_test

      @test_copy = Broadcasts::TestCopy.new(@broadcast, current_user)
      @message = @test_copy.message
    else
      Contact.transaction(joinable: false) { load_identities }
      @message = Broadcasts::EmailMessage.render(@broadcast, @identity) if @identity
      if @message&.content_error == :invalid_subject && @broadcast.subject.present?
        @render_error = t("broadcast_error.invalid_subject")
        @subject_contact_id = @identity.contact_id unless @broadcast.subject.match?(/[[:cntrl:]]/)
        render :show, status: :unprocessable_content
      end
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
    audience = Broadcasts::Audience.new(@broadcast).preview_identity_ids
    @has_audience = audience.any?
    @examples = !@has_audience || params[:examples] == "1"
    after = params[:after].to_s.to_i.clamp(0, 2**63 - 1)
    if @examples
      @identities = identities.where("id > ?", after).order(:id).limit(9).to_a
    else
      # Audience order is by contact. Identity IDs need not be increasing.
      cursor = audience.index(after)
      ids = audience.slice(cursor ? cursor + 1 : 0, 9)
      by_id = identities.where(id: ids).index_by(&:id)
      @identities = ids.filter_map { |id| by_id[id] }
    end
    @more = @identities.size > 8
    @identities.pop if @more
    @identity ||= @identities.first
    @sample = @identity && !audience.include?(@identity.id)
  end

  def preview_path
    options = params.permit(:identity_id, :after, :part, :examples).to_h.symbolize_keys
    options[:copy] = "test" if params[:copy] == "test" || !Broadcasts.dispatch_paused?
    workspace_broadcast_preview_path(@workspace, @broadcast, **options)
  end
end
