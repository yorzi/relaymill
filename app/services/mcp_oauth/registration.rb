module McpOauth
  # A public client's metadata describes what it may request later. It has no
  # workspace and receives no user authorization, secret or token here.
  class Registration
    MAX_BODY = 16.kilobytes
    PROTOCOL = {
      "token_endpoint_auth_method" => "none",
      "grant_types" => [ "authorization_code" ],
      "response_types" => [ "code" ]
    }.freeze

    def self.call(env)
      new.call(Rack::Request.new(env))
    end

    def call(request)
      issuer = McpOauth.issuer(request)
      return reply(404, error: "not_found") unless issuer
      return reply(415, error: "invalid_client_metadata") unless request.media_type == "application/json"

      body = request.body.read(MAX_BODY + 1).to_s
      return reply(413, error: "invalid_client_metadata") if body.bytesize > MAX_BODY

      data = JSON.parse(body, allow_duplicate_key: false, max_nesting: 8)
      return invalid unless data.is_a?(Hash) && PROTOCOL.all? { |key, expected| data.fetch(key, expected) == expected }
      name = data.fetch("client_name", "MCP client")
      return invalid unless name.is_a?(String) && name.present? && name.size <= 100 && !name.match?(/[[:cntrl:]]/)

      scope = data.fetch("scope", "mcp:read")
      return invalid unless scope.is_a?(String) && scope.match?(/\A\S+(?: \S+)*\z/)
      scopes = scope.split(" ")
      return invalid if scopes.uniq != scopes || (scopes - SCOPES).any?

      redirects = data["redirect_uris"]
      unless redirects.is_a?(Array) && redirects.size.between?(1, 8) && redirects.uniq == redirects && redirects.all? { |url| callback?(url) }
        return reply(400, error: "invalid_redirect_uri")
      end

      client = Doorkeeper::Application.create!(issuer: issuer, confidential: false, name: name.strip,
        redirect_uri: redirects.join("\n"), scopes: scopes.join(" "))
      reply(201, PROTOCOL.merge("client_id" => client.uid, "client_name" => client.name,
        "redirect_uris" => redirects, "scope" => client.scopes.to_s))
    rescue JSON::ParserError, ActiveRecord::RecordInvalid
      invalid
    end

    private

    # Preserve the S0 native client profile. Do not fetch supplied metadata.
    def callback?(value)
      return false unless value.is_a?(String) && value.bytesize <= 1024 && !value.match?(/[[:space:][:cntrl:]]/)

      uri = URI.parse(value)
      uri.is_a?(URI::HTTP) && uri.scheme == "http" && uri.host == "127.0.0.1" && uri.port.between?(1, 65_535) &&
        !uri.userinfo && !uri.fragment && uri.path.start_with?("/")
    rescue URI::InvalidURIError
      false
    end

    def invalid
      reply(400, error: "invalid_client_metadata")
    end

    def reply(status, body)
      [ status, { "content-type" => "application/json", "cache-control" => "no-store" }, [ JSON.generate(body) ] ]
    end
  end
end
