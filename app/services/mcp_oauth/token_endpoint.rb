module McpOauth
  # Public native clients post form bodies directly. Never accept credentials
  # from the query string, browser cookies or a second authentication scheme.
  class TokenEndpoint
    def self.call(env)
      new.call(Rack::Request.new(env))
    end

    def call(request)
      @issuer = McpOauth.issuer(request)
      return reply(404, error: "not_found") unless @issuer
      return invalid unless request.query_string.empty? && request.media_type == "application/x-www-form-urlencoded" &&
        request.get_header("HTTP_AUTHORIZATION").nil?

      request.body.rewind if request.body.respond_to?(:rewind)
      body = request.body.read(8193).to_s
      return reply(413, error: "invalid_request") if body.bytesize > 8192

      pairs = URI.decode_www_form(body)
      @form = pairs.to_h
      return invalid unless pairs.length == @form.length && @form.values.all? { |value| value.present? && value.ascii_only? }

      @client = Doorkeeper::OAuth::Client.find(@form["client_id"])
      return reply(400, error: "invalid_client") unless @client && !@client.confidential && @client.application.issuer == @issuer

      request.path_info == "/oauth/revoke" ? revoke : exchange
    rescue ArgumentError
      invalid
    rescue Doorkeeper::Errors::InvalidGrantReuse, ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey
      invalid_grant
    end

    private

    def exchange
      return invalid unless @form.keys.sort == %w[client_id code code_verifier grant_type redirect_uri resource]
      return reply(400, error: "unsupported_grant_type") unless @form["grant_type"] == "authorization_code"
      return reply(400, error: "invalid_target") unless @form["resource"] == "#{@issuer}/mcp"
      return invalid_grant unless @form["code_verifier"].match?(/\A[A-Za-z0-9._~-]{43,128}\z/)

      grant = Doorkeeper::AccessGrant.by_token(@form["code"])
      return invalid_grant unless grant && grant.application_id == @client.id && grant.redirect_uri == @form["redirect_uri"] &&
        grant.resource == @form["resource"] && grant.code_challenge_method == "S256" && grant.accessible?

      member = Membership.find(grant.membership_id)
      member.with_lock do
        next invalid_grant if grant.scopes.include?("mcp:write") && !%w[admin editor].include?(member.role)

        result = Doorkeeper::OAuth::AuthorizationCodeRequest.new(Doorkeeper.config, grant, @client, @form.symbolize_keys).authorize
        next invalid_grant unless result.is_a?(Doorkeeper::OAuth::TokenResponse)

        McpToken.attach!(member, result.token)
        reply(200, result.body)
      end
    end

    def revoke
      return invalid unless @form.key?("token") && (@form.keys - %w[client_id token token_type_hint]).empty?

      access = Doorkeeper::AccessToken.by_token(@form.fetch("token"))
      if access && access.application_id == @client.id && access.resource == "#{@issuer}/mcp"
        McpToken.find_by(oauth_access_token_id: access.id)&.revoke!
      end
      reply(200, {})
    end

    def invalid
      reply(400, error: "invalid_request")
    end

    def invalid_grant
      reply(400, error: "invalid_grant")
    end

    def reply(status, body)
      [ status, { "content-type" => "application/json", "cache-control" => "no-store", "pragma" => "no-cache" }, [ JSON.generate(body) ] ]
    end
  end
end
