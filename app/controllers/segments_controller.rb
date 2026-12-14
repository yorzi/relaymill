class SegmentsController < ApplicationController
  before_action :require_workspace_member
  before_action :no_store
  around_action :use_operator_language
  before_action :require_editor, only: %i[create suggest]
  rescue_from Segments::InvalidPredicateError, with: :invalid_predicate

  def index
    @assistant = Segments::Suggestion.new(current_membership)
    @segments = @workspace.segments.order(id: :desc)
    @segments = @segments.where("id < ?", params[:before].to_i) if params[:before].present?
    @segments = @segments.limit(51).to_a
    @more = @segments.size > 50
    @segments.pop if @more
  end

  def show
    @segment = @workspace.segments.find(params[:id])
    @preview = @segment.preview
  end

  def preview
    render json: draft.preview
  end

  def suggest
    input = params[:suggestion]
    unless input.is_a?(ActionController::Parameters) && input.keys.sort == %w[brief revision]
      raise Segments::Instruction::Invalid
    end
    result = Segments::Suggestion.new(current_membership).call(brief: input[:brief], revision: input[:revision])
    render json: result
  rescue Segments::Instruction::Invalid
    render json: { error: t("segment_ai.unsupported") }, status: :unprocessable_content
  rescue Segments::Suggestion::Unavailable
    render json: { error: t("segment_ai.changed") }, status: :conflict
  rescue Segments::Suggestion::Failed
    render json: { error: t("segment_ai.failed") }, status: :bad_gateway
  end

  def create
    segment = draft
    Segments::PredicateCompiler.new(segment.predicate)
    if segment.save
      render json: { location: workspace_segment_path(@workspace, segment) }, status: :created
    else
      render json: { error: t("segments.bad_name"), path: "name" }, status: :unprocessable_content
    end
  end

  private

  def use_operator_language(&action)
    I18n.with_locale(current_user.locale, &action)
  end

  def draft
    input = params[:segment]
    predicate = input[:predicate] if input.is_a?(ActionController::Parameters)
    # The compiler checks the entire tree, including unknown keys, before any contact query.
    @workspace.segments.build(name: input.is_a?(ActionController::Parameters) ? input[:name] : nil,
      predicate: predicate.is_a?(ActionController::Parameters) ? predicate.to_unsafe_h : nil)
  end

  def require_editor
    head :forbidden unless %w[admin editor].include?(current_membership.role)
  end

  def invalid_predicate(error)
    render json: { error: error.message, path: error.path }, status: :unprocessable_content
  end
end
