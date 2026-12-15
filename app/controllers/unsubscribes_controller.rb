class UnsubscribesController < ActionController::Base
  layout "unsubscribe"
  skip_forgery_protection only: :create
  before_action :resolve_target
  around_action :use_reader_language

  def show
    @unsubscribed = TopicUnsubscribe.recorded?(@target)
  end

  def create
    stop_all = request.request_parameters["unsubscribe_all"] == "yes" && @target["channel_type"] == "email" &&
      !request.request_parameters.key?("List-Unsubscribe")
    return head :bad_request unless stop_all || request.request_parameters["List-Unsubscribe"] == "One-Click"

    @all_topics ||= stop_all
    target = stop_all ? @target.merge("topic" => TopicUnsubscribe::ALL_TOPICS) : @target
    TopicUnsubscribe.record!(target, token: @token)
    @unsubscribed = true
    render :show
  end

  private

  def use_reader_language(&action)
    # Choose the page language independently of the signed target and any operator session.
    locale = params[:locale].presence_in(%w[en zh-CN])
    locale ||= request.headers["Accept-Language"].to_s.match?(/\Azh(?:-Hans)?(?:-CN)?(?:,|\z)/i) ? "zh-CN" : "en"
    I18n.with_locale(locale, &action)
  end

  def resolve_target
    response.set_header("Referrer-Policy", "no-referrer")
    no_store
    @token = params[:token]
    @target = TopicUnsubscribe.resolve(@token)
    return head :not_found unless @target

    @all_topics = TopicUnsubscribe.recorded?(@target.merge("topic" => TopicUnsubscribe::ALL_TOPICS))

    @workspace_name = Workspace.find(@target.fetch("workspace_id")).name
    @channel = @target.fetch("channel_type")
    @topic = @target.fetch("topic")
  end
end
