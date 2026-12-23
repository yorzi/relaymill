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
    I18n.with_locale(locale || preferred_language, &action)
  end

  def preferred_language
    # Rack keeps the reader's order, so equal weights favor the first match.
    matches = Rack::Utils.q_values(request.accept_language.to_s.downcase(:ascii)).filter_map do |language, weight|
      next unless weight.positive? && weight <= 1

      case language
      when /\Azh(?:-hans)?(?:-cn)?\z/ then [ "zh-CN", weight ]
      when /\Aen(?:-[a-z0-9]{1,8})*\z/ then [ "en", weight ]
      end
    end
    matches.max_by(&:last)&.first || "en"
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
