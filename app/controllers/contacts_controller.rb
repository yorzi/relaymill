class ContactsController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  around_action :use_account_language
  before_action :require_editor, only: %i[create add_identity edit update]
  before_action :load_contact, only: %i[show edit update add_identity]

  def index
    records = @workspace.contacts.order(id: :desc)
    records = records.where("id < ?", params[:before].to_i) if params[:before].present?
    @contacts = records.limit(51).to_a
    @more = @contacts.size > 50
    @contacts.pop if @more
  end

  def show
  end

  def lookup
    input = request.request_parameters["lookup"]
    return head :bad_request unless input.is_a?(Hash) && input.keys.sort == %w[address channel_type] &&
      input.values.all?(String) && ChannelIdentity::CHANNELS.key?(input["channel_type"])

    channel = input["channel_type"]
    address = ChannelIdentity.new(channel_type: channel, address: input["address"]).normalized_address
    return head :bad_request if address.blank? || address.length > 320 || address.match?(/[[:cntrl:]]/)

    digest = ChannelIdentity.digest_for(@workspace.id, channel, address)
    match = ChannelIdentity.select(:id, :contact_id, :address_version)
      .find_by(workspace_id: @workspace.id, channel_type: channel, address_digest: digest)
    if match
      redirect_to workspace_contact_path(@workspace, match.contact_id, anchor: match.lookup_anchor), status: :see_other
    else
      flash[:lookup_miss] = channel
      redirect_to workspace_contacts_path(@workspace), status: :see_other
    end
  end

  def edit
    @revision = @contact.profile_revision
    @tags = @contact.tags.join("\n")
  end

  def update
    input = params[:contact]
    unless input.is_a?(ActionController::Parameters) && input.keys.sort == %w[locale name revision tags] &&
        input.values.all?(String)
      return head :bad_request
    end

    result = @contact.with_lock do
      next :forbidden unless @workspace.memberships.where(role: %w[admin editor]).exists?(id: current_membership.id, user_id: current_user.id)
      @revision = @contact.profile_revision
      next :conflict unless input[:revision] == @revision

      @tags = input[:tags]
      @contact.name = input[:name].strip.presence
      @contact.locale = input[:locale]
      @contact.tags = @tags.lines.map(&:strip).reject(&:empty?).uniq
      @contact.save ? :saved : :invalid
    end

    case result
    when :forbidden then head :forbidden
    when :conflict
      edit
      flash.now[:alert] = t("contacts.profile.conflict")
      render :edit, status: :conflict
    when :invalid
      flash.now[:alert] = t("contacts.profile.invalid")
      render :edit, status: :unprocessable_content
    when :saved
      redirect_to workspace_contact_path(@workspace, @contact), notice: t("contacts.profile.saved"), status: :see_other
    end
  end

  def add_identity
    input = params.expect(identity: %i[channel_type address])
    @contact.with_lock do
      @contact.build_identity(channel_type: input[:channel_type], address: input[:address])
      @contact.save!
    end
    redirect_to workspace_contact_path(@workspace, @contact), status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    @contact.reload
    flash.now[:alert] = t("contacts.invalid_identity")
    render :show, status: :unprocessable_content
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  def create
    input = params.expect(contact: %i[name locale channel_type address])
    contact = @workspace.contacts.build(name: input[:name], locale: input[:locale])
    contact.build_identity(channel_type: input[:channel_type], address: input[:address])
    contact.save!
    redirect_to workspace_contact_path(@workspace, contact), status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    flash.now[:alert] = t("contacts.invalid_contact")
    index
    render :index, status: :unprocessable_content
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  private

  def use_account_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end

  def load_contact
    @contact = @workspace.contacts.find(params[:id])
  end

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end
end
