class UnsubscribesController < ActionController::Base
  layout "unsubscribe"
  skip_forgery_protection only: :create
  before_action :resolve_target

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

  def resolve_target
    response.set_header("Referrer-Policy", "no-referrer")
    no_store
    @token = params[:token]
    @target = TopicUnsubscribe.resolve(@token)
    return head :not_found unless @target

    @all_topics = TopicUnsubscribe.recorded?(@target.merge("topic" => TopicUnsubscribe::ALL_TOPICS))

    @workspace_name = Workspace.find(@target.fetch("workspace_id")).name
    @channel = ChannelIdentity::CHANNELS.fetch(@target.fetch("channel_type"))
    @topic = @target.fetch("topic").tr("-", "_").humanize
  end
end
