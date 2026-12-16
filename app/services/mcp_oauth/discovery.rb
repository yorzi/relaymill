module McpOauth
  class Discovery
    def self.call(env)
      request = Rack::Request.new(env)
      issuer = McpOauth.issuer(request)
      return [ 404, { "cache-control" => "no-store" }, [] ] unless issuer

      body = if request.path_info == "/.well-known/oauth-authorization-server"
        {
          issuer: issuer, authorization_endpoint: "#{issuer}/oauth/authorize", token_endpoint: "#{issuer}/oauth/token",
          revocation_endpoint: "#{issuer}/oauth/revoke", registration_endpoint: "#{issuer}/oauth/register",
          token_endpoint_auth_methods_supported: [ "none" ], revocation_endpoint_auth_methods_supported: [ "none" ],
          response_types_supported: [ "code" ], grant_types_supported: [ "authorization_code" ],
          code_challenge_methods_supported: [ "S256" ], authorization_response_iss_parameter_supported: true,
          scopes_supported: SCOPES
        }
      else
        { resource: "#{issuer}/mcp", authorization_servers: [ issuer ], scopes_supported: SCOPES,
          bearer_methods_supported: [ "header" ] }
      end
      [ 200, { "content-type" => "application/json", "cache-control" => "no-store" }, [ JSON.generate(body) ] ]
    end
  end
end
