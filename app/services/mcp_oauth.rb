module McpOauth
  SCOPES = %w[mcp:read mcp:write].freeze

  # Pin the issuer in instance configuration, independently of Host headers.
  # Keep existing installations on their current workspace-token path.
  def self.issuer(request)
    return if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

    value = ENV["RELAYMILL_MCP_ORIGIN"]
    return unless value.present? && value == request.base_url

    uri = URI.parse(value)
    return unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.port.between?(1, 65_535)
    return if uri.userinfo || uri.fragment || uri.query || uri.path.present?
    return unless uri.scheme == "https" || uri.host == "127.0.0.1"

    value
  rescue URI::InvalidURIError
    nil
  end
end
