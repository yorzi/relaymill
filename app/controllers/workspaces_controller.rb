class WorkspacesController < ApplicationController
  around_action :use_account_language

  def show
    return unless current_membership

    @reviews = WorkspaceReviewSummary.new(current_membership, current_user.locale)
    @held = Delivery.where(workspace_id: current_membership.workspace_id, marketing: true, status: "unknown")
      .where.not(broadcast_id: nil).where.not(broadcast_approval_id: nil)
      .group(:broadcast_approval_id, :broadcast_id).order(broadcast_approval_id: :desc).limit(3)
      .pluck(:broadcast_approval_id, :broadcast_id, Arel.sql("COUNT(*)"))
    @saved_count = @reviews.broadcasts.where(status: "approved", schedule_state: "scheduled").count
    @inactive_count = BroadcastApproval.inactive_schedules(current_membership.workspace_id).count
  end

  def language
    return head :bad_request unless %w[en zh-CN].include?(params[:locale])

    current_user.update!(locale: params[:locale])
    redirect_to root_path, status: :see_other
  end

  def create
    workspace = Workspace.transaction do
      created = Workspace.create!(name: params[:name])
      created.memberships.create!(user: current_user, role: "admin")
      created
    end
    activate(workspace.id)
    redirect_to root_path, status: :see_other
  rescue ActiveRecord::RecordInvalid
    flash.now[:alert] = t("workspace_home.invalid_name")
    show
    render :show, status: :unprocessable_content
  end

  def select
    activate(current_user.workspaces.find(params[:id]).id)
    redirect_to root_path, status: :see_other
  end

  def switch
    pending = session[:workspace_switch]
    return head :not_found unless pending && WorkspaceLink.page_request?(request) && request.query_string.empty? &&
      request.media_type == "application/x-www-form-urlencoded" &&
      (request.request_parameters.keys - %w[utf8 authenticity_token commit switch_token]).empty? &&
      pending["token"] == request.request_parameters["switch_token"]

    session.delete(:workspace_switch)
    return head :not_found unless pending["login"] == current_session.id && pending["user"] == current_user.id &&
      pending["source"] == current_membership&.cache_key_with_version && pending["expires"] > Time.current.to_i

    link = WorkspaceLink.new(**pending.fetch("link").symbolize_keys)
    member = link.membership(current_user)
    return head :not_found unless member && pending["target"] == member.cache_key_with_version

    activate(member.workspace_id)
    redirect_to link.path, status: :see_other
  end

  private

  def activate(id)
    session.delete(:workspace_switch)
    session.delete(:broadcast_review)
    session.delete(:email_opt_out_review)
    session[:workspace_id] = id
  end

  def use_account_language(&action)
    no_store
    I18n.with_locale(current_user.locale, &action)
  end
end
