class UnsubscribesController < ActionController::Base
  layout "unsubscribe"
  skip_forgery_protection only: :create
  before_action :resolve_target

  def show
    @unsubscribed = TopicUnsubscribe.recorded?(@target)
  end

  def create
    return head :bad_request unless request.request_parameters["List-Unsubscribe"] == "One-Click"

    TopicUnsubscribe.record!(@target)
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

    @workspace_name = Workspace.find(@target.fetch("workspace_id")).name
    @channel = ChannelIdentity::CHANNELS.fetch(@target.fetch("channel_type"))
    @topic = @target.fetch("topic").tr("-", "_").humanize
  end
end
