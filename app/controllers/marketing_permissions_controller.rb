class MarketingPermissionsController < ApplicationController
  before_action :require_workspace_member
  before_action :load_identity

  def show
  end

  def create
    return head :forbidden unless %w[admin editor].include?(current_membership.role)

    input = params.expect(permission: %i[address_version topic source granted_at])
    @identity.with_lock do
      if input[:address_version] != @identity.address_version.to_s
        return head :conflict
      end
      if @identity.topic_opted_out?(input[:topic])
        flash.now[:alert] = "This topic is unsubscribed."
        return render :show, status: :conflict
      end
      permission = @identity.marketing_permissions.find_or_create_by!(address_version: @identity.address_version, topic: input[:topic]) do |record|
        record.assign_attributes(source: input[:source], granted_at: input[:granted_at], recorded_by: current_user)
      end
      @identity.update!(subscribed: true) if permission.previously_new_record?
    end
    redirect_to workspace_contact_identity_permission_path(@workspace, @contact, @identity), status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = "Enter a topic key, a consent source and a valid consent time in the past."
    render :show, status: :unprocessable_content
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  private

  def load_identity
    @contact = @workspace.contacts.find(params[:contact_id])
    @identity = @contact.channel_identities.find(params[:identity_id])
  end
end
