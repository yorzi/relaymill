Rack::Attack.throttle("identity submissions per IP", limit: 12, period: 1.minute) do |request|
  path = ActionDispatch::Journey::Router::Utils.normalize_path(request.path_info)
  if request.post? && path.match?(%r{\A/(?:session|registration|bootstrap)(?:\.[^/]+)?\z})
    request.ip
  end
end
