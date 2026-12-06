class ContactsController < ApplicationController
  before_action :require_workspace_member
  before_action :require_editor, only: %i[create add_identity]

  def index
    records = @workspace.contacts.order(id: :desc)
    records = records.where("id < ?", params[:before].to_i) if params[:before].present?
    @contacts = records.limit(51).to_a
    @more = @contacts.size > 50
    @contacts.pop if @more
  end

  def show
    @contact = @workspace.contacts.find(params[:id])
  end

  def add_identity
    @contact = @workspace.contacts.find(params[:id])
    input = params.expect(identity: %i[channel_type address])
    @contact.with_lock do
      @contact.build_identity(channel_type: input[:channel_type], address: input[:address])
      @contact.save!
    end
    redirect_to workspace_contact_path(@workspace, @contact), status: :see_other
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    @contact.reload
    flash.now[:alert] = "Check the channel address. Each address can be registered only once per channel in this workspace."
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
    flash.now[:alert] = "Check the contact details and use an address not already registered for this channel."
    index
    render :index, status: :unprocessable_content
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  private

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end
end
