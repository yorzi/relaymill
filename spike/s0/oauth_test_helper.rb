# frozen_string_literal: true

require "rack/test"
require "nokogiri"
require "base64"
require "json"
require "uri"

module S0
  # Browser and public client used exclusively by the local qualification.
  # All authorization state, codes, cookies and credentials stay in memory.
  class OAuthTestClient
    CALLBACK = "http://127.0.0.1:43210/callback"
    attr_reader :http

    def initialize
      @http = Rack::Test::Session.new(Rack::MockSession.new(App, URI(ORIGIN).authority))
    end

    def register!(scopes: ["mcp:read"])
      http.post("#{ORIGIN}/oauth/register", JSON.generate(client_name: "S0 client",
        redirect_uris: [CALLBACK], token_endpoint_auth_method: "none", scope: scopes.join(" ")),
        "CONTENT_TYPE" => "application/json")
      expect_status!(201)
      JSON.parse(http.last_response.body).fetch("client_id")
    end

    def login!(email:, password:)
      http.get("#{ORIGIN}/login")
      expect_status!(200)
      http.post("#{ORIGIN}/login", email: email, password: password,
        authenticity_token: form_value("authenticity_token"))
      expect_status!(302)
    end

    def authorize!(client:, workspace:, scopes:, verifier:, resource: RESOURCE)
      state = SecureRandom.urlsafe_base64
      challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
      http.get("#{ORIGIN}/oauth/authorize", response_type: "code", client_id: client,
        redirect_uri: CALLBACK, code_challenge: challenge, code_challenge_method: "S256",
        scope: scopes.join(" "), resource: resource, state: state)
      expect_status!(200)
      http.post("#{ORIGIN}/oauth/authorize", workspace_id: workspace.id, decision: "allow",
        authenticity_token: form_value("authenticity_token"), request_id: form_value("request_id"))
      expect_status!(302)
      callback = URI(http.last_response.location)
      fields = URI.decode_www_form(callback.query).to_h
      callback.query = nil
      raise "Invalid OAuth callback" unless callback.to_s == CALLBACK && fields.fetch("state") == state
      fields.fetch("code")
    end

    def exchange(client:, code:, verifier:, resource: RESOURCE)
      http.post("#{ORIGIN}/oauth/token", client_id: client, grant_type: "authorization_code",
        redirect_uri: CALLBACK, code: code, code_verifier: verifier, resource: resource)
    end

    def revoke(client:, token:)
      http.post("#{ORIGIN}/oauth/revoke", client_id: client, token: token)
    end

    private

    def form_value(name)
      Nokogiri::HTML(http.last_response.body).at_css("input[name='#{name}']")["value"]
    end

    def expect_status!(expected)
      actual = http.last_response.status
      raise "Expected HTTP #{expected}, received #{actual}" unless actual == expected
    end
  end
end
