# Use a single normalized path per request. Never include supplied credentials,
# link tokens, or account identifiers in the cache keys.
normalized_path = lambda do |request|
  request.env["relaymill.throttle_path"] ||= ActionDispatch::Journey::Router::Utils.normalize_path(request.path_info)
end

Rack::Attack.throttled_response_retry_after_header = true

Rack::Attack.throttle("identity submissions per IP", limit: 12, period: 1.minute) do |request|
  path = normalized_path.call(request)
  identity = request.post? && path.match?(%r{\A/(?:session|registration|workspace_join|bootstrap)(?:\.[^/]+)?\z})
  recovery = (request.post? || request.patch? || request.put?) && path.match?(%r{\A/password(?:\.[^/]+)?\z})
  review = (request.patch? || request.put? || request.post?) &&
    path.match?(%r{\A/workspaces/[0-9]+/members/[0-9]+(?:\.[^/]+)?\z})
  if identity || recovery || review
    request.ip
  end
end

Rack::Attack.throttle("email tracking requests per IP", limit: 240, period: 1.minute) do |request|
  request.ip if normalized_path.call(request).start_with?("/mail/")
end

# Scanners opening links cannot exhaust the POST budget for withdrawal.
Rack::Attack.throttle("unsubscribe per IP and operation", limit: 240, period: 1.minute) do |request|
  if normalized_path.call(request) == "/unsubscribe"
    operation = request.post? ? "withdraw" : "view"
    "#{operation}:#{request.ip}"
  end
end

Rack::Attack.throttle("MCP requests per IP", limit: 120, period: 1.minute) do |request|
  request.ip if normalized_path.call(request) == "/mcp"
end

Rack::Attack.throttle("SES notifications per IP", limit: 600, period: 1.minute) do |request|
  request.ip if request.post? && normalized_path.call(request).start_with?("/ses/notifications/")
end

Rack::Attack.throttle("MCP client registrations per IP", limit: 12, period: 1.minute) do |request|
  request.ip if request.post? && normalized_path.call(request) == "/oauth/register"
end

Rack::Attack.throttle("MCP OAuth operations per IP and action", limit: 60, period: 1.minute) do |request|
  path = normalized_path.call(request)
  "#{path}:#{request.ip}" if %w[/oauth/authorize /oauth/token /oauth/revoke].include?(path)
end
