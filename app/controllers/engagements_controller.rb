class EngagementsController < ActionController::Base
  PIXEL = Base64.strict_decode64("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7").freeze

  def show
    no_store
    response.set_header("Referrer-Policy", "no-referrer")
    response.set_header("X-Robots-Tag", "noindex, nofollow")
    action = request.path_parameters.fetch(:signal)
    query = request.query_parameters
    return head :bad_request if query.keys.difference(%w[token url_id]).any?

    time = Time.current
    visit = Broadcasts::Engagement.resolve(action, query["token"], query["url_id"])
    return head :not_found unless visit
    destination = visit.link&.verified_destination
    return head :not_found if action == "click" && !destination

    Broadcasts::Engagement.record(visit, action, request, time)
    case action
    when "click"
      # Only the verified, server-registered URL can become Location.
      response.set_header("Location", destination)
      head :found
    when "open"
      send_data PIXEL, type: "image/gif", disposition: "inline"
    else
      head :no_content
    end
  end
end
