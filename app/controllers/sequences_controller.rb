class SequencesController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  around_action :use_operator_language
  before_action :require_editor, only: %i[new create edit revise change]
  before_action :load_sequence, except: %i[index new create]
  before_action :load_version, only: %i[show decide change retry_delivery]
  rescue_from BroadcastApproval::Forbidden, with: -> { head :forbidden }
  rescue_from SequenceVersion::Conflict, with: -> { head :conflict }

  def index
    @sequences = @workspace.sequences.order(id: :desc)
  end

  def new
    @fields = { "starts_at" => Time.current, "period_hours" => 24 }
    @steps = [ { "offset_minutes" => 0 }, { "offset_minutes" => 60 } ]
    compose
  end

  def edit
    last = @sequence.versions.order(:revision).last!
    @replaces = last.id
    @fields = last.attributes.slice(*SequenceVersion::FIELDS).except("expand_now")
    @steps = last.steps.map(&:attributes)
    compose
  end

  def create
    submit
  end

  def revise
    submit
  end

  def show
    @changed = @version.status == "superseded" || !@version.matches?
    @expired = @version.ends_at && @version.ends_at <= Time.current
    @entries = @version.enrollments.preload(:current_step, deliveries: { delivery_attempts: :delivery_receipts }).order(id: :desc)
    @entries = @entries.where(id: ...params.expect(:before).to_i) if params[:before].present?
    @entries = @entries.limit(51).to_a
  end

  def decide
    decision = params.expect(:decision)
    return head :unprocessable_content unless %w[approved rejected revoked].include?(decision)
    finish(@version.decide!(current_user, decision))
  end

  def change
    entry = @version.enrollments.find(params.expect(:entry_id))
    finish(entry.change!(current_user, params.expect(:operation)))
  end

  def retry_delivery
    return head :forbidden unless current_membership.can_retry_delivery?
    return head :unprocessable_content unless params[:confirm] == "1"

    entry = @version.enrollments.find(params.expect(:entry_id))
    delivery = entry.deliveries.find(params.expect(:delivery_id))
    attempt = Sequences::Dispatch.retry_failed(delivery, attempt_id: params.expect(:attempt_id), user: current_user)
    flash[:sequence_result] = t(attempt ? "flow.retried" : "flow.no_retry")
    redirect_to review_workspace_sequence_path(@workspace, @sequence, @version, before: entry.id + 1,
      anchor: "entry-#{entry.id}"), status: :see_other
  end

  private

  def use_operator_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end

  def load_sequence
    @sequence = @workspace.sequences.find(params[:id])
  end

  def load_version
    @version = params[:version_id] ? @sequence.versions.find(params[:version_id]) : @sequence.versions.order(:revision).last!
  end

  def submit
    data = params.require(:sequence).permit(:name, :replaces, *SequenceVersion::FIELDS, steps: [ *SequenceStep::FIELDS, :remove ]).to_h
    @replaces = data["replaces"]
    @fields = data.except("steps")
    @steps = data.fetch("steps", {}).values.reject { |step| step["remove"] == "1" }
    if params[:append]
      @steps << {}
      return compose
    end
    raise SequenceVersion::Conflict if @sequence && (@replaces.blank? || params[:replace] != "1")

    version = Sequence.transaction do
      record = @sequence || @workspace.sequences.create!(name: data["name"])
      SequenceVersion.submit!(record, current_user, attributes: @fields, steps: @steps, replaces: @replaces)
    end
    redirect_to review_workspace_sequence_path(@workspace, version.sequence, version), status: :see_other
  rescue ActiveRecord::RecordInvalid, SequenceVersion::Invalid, BroadcastApproval::InvalidSubmission
    flash.now[:alert] = t("flow.invalid")
    compose(status: :unprocessable_content)
  end

  def compose(status: :ok)
    @senders = @workspace.channel_accounts.campaign_senders.order(:id)
    @sources = @senders.where(provider: "aws_ses")
    @order_sources = RelayMill::Connectors::Orders.sources(@workspace.id)
    @segments = @workspace.segments.order(:name)
    render :compose, status: status
  end

  def finish(result)
    return head :conflict unless result == :ok
    redirect_to review_workspace_sequence_path(@workspace, @sequence, @version), status: :see_other
  end
end
