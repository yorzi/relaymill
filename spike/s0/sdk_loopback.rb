# frozen_string_literal: true

require "puma"
require "minitest"

# Bind first so the issuer, resource metadata and SDK agree on the same ephemeral port.
observed = []
server = Puma::Server.new(lambda do |env|
  result = S0::App.call(env)
  observed << [env.fetch("REQUEST_METHOD"), env.fetch("PATH_INFO"), result.first]
  result
end)
server.add_tcp_listener("127.0.0.1", 0)
ENV["RELAYMILL_S0_PORT"] = server.connected_ports.fetch(0).to_s
require_relative "app"
require_relative "oauth_test_helper"
require "minitest/autorun"

class SdkLoopbackTest < Minitest::Test
  class << self
    attr_accessor :server, :observed
  end

  def setup
    self.class.server.run
    @password = SecureRandom.hex(24)
    @actor = S0::User.create!(email: "operator@example.test", password: @password)
    @own = S0::Workspace.create!(name: "Aster")
    @other = S0::Workspace.create!(name: "Birch")
    S0::Membership.create!(user: @actor, workspace: @own)
    # The same person belongs to both spaces. Each credential still selects just one.
    S0::Membership.create!(user: @actor, workspace: @other)
  end

  def teardown
    self.class.server.stop(true)
  end

  def test_official_client_with_workspace_and_oauth_tokens
    _record, token = S0::WorkspaceCredential.issue!(user: @actor, workspace: @own, scopes: S0::SCOPES)
    workspace_http = MCP::Client::HTTP.new(url: S0::RESOURCE, headers: {"Authorization" => "Bearer #{token}"})
    exercise_tools(workspace_http, @own, @other)

    provider = oauth_provider(@other)
    oauth_http = MCP::Client::HTTP.new(url: S0::RESOURCE, oauth: provider)
    exercise_tools(oauth_http, @other, @own)

    # Keep path and status only. Discoveries, registration, code exchange and MCP
    # requests above crossed TCP; the consent form was exercised with a Rack browser.
    traffic = self.class.observed
    assert_includes traffic, ["POST", "/mcp", 401]
    assert_includes traffic, ["GET", "/.well-known/oauth-protected-resource/mcp", 200]
    assert_includes traffic, ["GET", "/.well-known/oauth-authorization-server", 200]
    assert_includes traffic, ["POST", "/oauth/register", 201]
    assert_includes traffic, ["POST", "/oauth/token", 200]
    assert_includes traffic, ["POST", "/mcp", 200]
  end

  private

  def exercise_tools(transport, permitted, foreign)
    transport.connect(protocol_version: "2025-11-25")
    assert_equal "2025-11-25", transport.server_info.fetch("protocolVersion")
    client = MCP::Client.new(transport: transport)
    assert_equal %w[workspace_probe workspace_rename_probe], client.tools.map(&:name).sort
    call = ->(name, **arguments) { client.call_tool(name: name, arguments: arguments).fetch("result") }
    read = call.call("workspace_probe", workspace_id: permitted.id)
    assert_equal permitted.name, read.fetch("content").first.fetch("text")
    original = foreign.reload.name
    foreign_read = call.call("workspace_probe", workspace_id: foreign.id)
    assert_equal true, foreign_read.fetch("isError")
    refute_includes foreign_read.to_json, original
    denied = call.call("workspace_rename_probe", workspace_id: foreign.id, name: "Unreachable")
    assert_equal true, denied.fetch("isError")
    assert_equal original, foreign.reload.name
    new_name = "#{permitted.name} reviewed"
    written = call.call("workspace_rename_probe", workspace_id: permitted.id, name: new_name)
    assert_equal new_name, written.fetch("content").first.fetch("text")
    assert_equal new_name, permitted.reload.name
  ensure
    transport.close
  end

  def oauth_provider(workspace)
    browser = S0::OAuthTestClient.new
    browser.login!(email: @actor.email, password: @password)
    callback = S0::OAuthTestClient::CALLBACK
    result = nil
    consent = lambda do |authorization_url|
      url = URI(authorization_url.to_s)
      assert_equal S0::ORIGIN + "/oauth/authorize", url.to_s.split("?").first
      browser.http.get(url.to_s)
      assert_equal 200, browser.http.last_response.status
      form = Nokogiri::HTML(browser.http.last_response.body)
      fields = form.css("input[type=hidden]").to_h { |input| [input["name"], input["value"]] }
      browser.http.post(S0::ORIGIN + "/oauth/authorize", fields.merge("workspace_id" => workspace.id, "decision" => "allow"))
      assert_equal 302, browser.http.last_response.status
      redirected = URI(browser.http.last_response.location)
      assert_equal callback, redirected.to_s.split("?").first
      params = URI.decode_www_form(redirected.query).to_h
      result = params.values_at("code", "state")
    end
    MCP::Client::OAuth::Provider.new(redirect_uri: callback,
      client_metadata: {client_name: "S0 loopback client", redirect_uris: [callback],
        grant_types: ["authorization_code"], response_types: ["code"], token_endpoint_auth_method: "none",
        scope: S0::SCOPES.join(" ")},
      redirect_handler: consent, callback_handler: -> { result })
  end
end

SdkLoopbackTest.server = server
SdkLoopbackTest.observed = observed
