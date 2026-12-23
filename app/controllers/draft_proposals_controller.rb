class DraftProposalsController < ApplicationController
  before_action :require_workspace_member
  before_action :require_editor
  before_action :no_store

  def index
    if params.key?(:connector) || params.key?(:material)
      load_material(params)
      return if performed?
    end
    load_suggestions
  end

  def create
    input = params.expect(suggestion: %i[brief language topic revision connector material material_revision])
    if %i[connector material material_revision].any? { |key| input.key?(key) }
      load_material(input)
      return if performed?
      return head :conflict if input[:material_revision] != @material.revision || Broadcasts.dispatch_paused?
    end
    setting = @workspace.llm_settings.find_by!(active: true)
    return head :conflict unless input[:revision] == setting.cache_key_with_version
    return head :unprocessable_content unless MarketingPermission::TOPIC.match?(input[:topic].to_s)

    copy = DraftWriter.call(setting, language: input[:language], brief: input[:brief])
    DraftProposal.suggest!(current_membership, source: setting.provider, topic: input[:topic], **copy)
    redirect_to workspace_draft_proposals_path(@workspace), status: :see_other
  rescue DraftWriter::Failed, ActiveRecord::RecordInvalid
    flash.now[:alert] = current_user.locale == "zh-CN" ? "未生成建议，请检查简报内容、返回格式和模型设置。" :
      "No draft was created. Check the brief, response format or model settings."
    @submitted = input
    load_suggestions
    render :index, status: :unprocessable_content
  rescue DraftProposal::Unavailable
    head :forbidden
  end

  def confirm
    draft = proposals.find(params[:id]).resolve!(current_membership, confirm: true)
    redirect_to workspace_broadcast_path(@workspace, draft), status: :see_other
  rescue DraftProposal::Unavailable
    # resolve! reloads the member under lock. Never render private copy
    # after an editor has lost access during confirmation.
    return head :forbidden unless current_user.memberships.exists?(id: current_membership.id,
      workspace: @workspace, role: %w[admin editor])

    @confirmation_failed = true
    load_suggestions
    render :index, status: :conflict
  end

  def discard
    proposals.find(params[:id]).resolve!(current_membership, confirm: false)
    redirect_to workspace_draft_proposals_path(@workspace), status: :see_other
  rescue DraftProposal::Unavailable
    head :conflict
  end

  private

  def load_material(input)
    @connector = input[:connector]
    @reference = input[:material]
    @material = RelayMill::Connectors::DraftSources.find(current_membership, @connector, @reference)
    head :not_found unless @material
  end

  def load_suggestions
    @proposals = proposals.where(discarded_at: nil, confirmed_at: nil).order(id: :desc).limit(20)
    token_ids = @proposals.filter_map(&:mcp_token_id)
    @writable_token_ids = DraftProposal.writable_tokens(current_membership).where(id: token_ids).pluck(:id)
    @setting = @workspace.llm_settings.find_by(active: true)
  end

  def proposals
    DraftProposal.where(workspace: @workspace, membership: current_membership, user: current_user)
  end

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end
end
