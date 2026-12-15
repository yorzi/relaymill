class MarketingPermissionsController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  around_action :use_account_language
  before_action :load_identity

  def show
  end

  def create
    return head :forbidden unless %w[admin editor].include?(current_membership.role)

    input = params.expect(permission: %i[address_version topic source granted_at])
    @identity.with_lock do
      if input[:address_version] != @identity.address_version.to_s
        return conflict(:changed)
      end
      if @identity.topic_opted_out?(input[:topic])
        return conflict(:withdrawn)
      end
      permission = @identity.marketing_permissions.find_or_create_by!(address_version: @identity.address_version, topic: input[:topic]) do |record|
        record.assign_attributes(source: input[:source], granted_at: input[:granted_at], recorded_by: current_user)
      end
      @identity.update!(subscribed: true) if permission.previously_new_record?
    end
    redirect_to workspace_contact_identity_permission_path(@workspace, @contact, @identity), status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = t("permissions.invalid")
    render :show, status: :unprocessable_content
  rescue ActiveRecord::Encryption::Errors::Base
    head :service_unavailable
  end

  def record_tracking
    return head :forbidden unless %w[admin editor].include?(current_membership.role)

    input = params.expect(tracking: %i[permission_id source granted_at retain_until disclosed])
    @identity.with_lock do
      permission = current_permission(input[:permission_id])
      return conflict(:ineligible) unless @identity.channel_type == "email" &&
        @identity.recipient_status(topic: permission.topic, version: permission.address_version) == :permission_recorded
      return tracking_error unless input[:disclosed] == "1"

      previous = TrackingConsent.where(marketing_permission: permission).order(:id).last
      consent = TrackingConsent.new(input.slice(:source, :granted_at, :retain_until))
      consent.assign_attributes(marketing_permission: permission, recorded_by: current_user)
      if previous && (!previous.revoked_at || !consent.granted_at || consent.granted_at <= previous.revoked_at)
        return conflict(:check_tracking)
      end
      consent.save!
    end
    redirect_to workspace_contact_identity_permission_path(@workspace, @contact, @identity), status: :see_other
  rescue ActiveRecord::RecordInvalid
    tracking_error
  end

  def revoke_tracking
    return head :forbidden unless %w[admin editor].include?(current_membership.role)

    @identity.with_lock do
      permission = current_permission(params[:permission_id])
      TrackingConsent.find_by!(marketing_permission: permission, reference: params[:reference]).revoke!(current_user)
    end
    redirect_to workspace_contact_identity_permission_path(@workspace, @contact, @identity), status: :see_other
  end

  private

  def use_account_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end

  def current_permission(id)
    @identity.marketing_permissions.find_by!(id: id, address_version: @identity.address_version)
  end

  def tracking_error
    @tracking_error_id = params.dig(:tracking, :permission_id).to_s
    flash.now[:alert] = t("permissions.invalid_tracking")
    render :show, status: :unprocessable_content
  end

  def conflict(reason)
    flash.now[:alert] = t("permissions.#{reason}")
    render :show, status: :conflict
  end

  def load_identity
    @contact = @workspace.contacts.find(params[:contact_id])
    @identity = @contact.channel_identities.find(params[:identity_id])
  end
end
