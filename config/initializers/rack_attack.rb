Rack::Attack.throttle("identity submissions per IP", limit: 12, period: 1.minute) do |request|
  path = ActionDispatch::Journey::Router::Utils.normalize_path(request.path_info)
  identity = request.post? && path.match?(%r{\A/(?:session|registration|bootstrap)(?:\.[^/]+)?\z})
  recovery = (request.post? || request.patch? || request.put?) && path.match?(%r{\A/password(?:\.[^/]+)?\z})
  if identity || recovery
    request.ip
  end
end

Rack::Attack.throttle("email tracking requests per IP", limit: 240, period: 1.minute) do |request|
  path = ActionDispatch::Journey::Router::Utils.normalize_path(request.path_info)
  request.ip if path.start_with?("/mail/")
end
