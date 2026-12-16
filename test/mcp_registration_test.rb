require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"
require_relative "../db/migrate/20261216000100_create_mcp_oauth_applications"

class McpRegistrationTest < ActiveSupport::TestCase
  CALLBACK = "http://127.0.0.1:43210/callback"

  setup do
    @origin = ENV["RELAYMILL_MCP_ORIGIN"]
    ENV["RELAYMILL_MCP_ORIGIN"] = "https://localhost"
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "mcp-registration-#{SecureRandom.hex(8)}"
    @http = Rack::MockRequest.new(Rails.application)
  end

  teardown do
    ENV["RELAYMILL_MCP_ORIGIN"] = @origin
    Rack::Attack.cache.prefix = @prefix
  end

  test "public registration records the issuer and exact callbacks and confers no authority" do
    tag = SecureRandom.hex(16)
    TestLogAudit.watch(:client_name, tag)
    params = { client_name: "离线 #{tag}", redirect_uris: [ CALLBACK, CALLBACK + "/two" ],
      token_endpoint_auth_method: "none", grant_types: [ "authorization_code" ], response_types: [ "code" ],
      scope: "mcp:read mcp:write" }
    assert_no_difference [ "Membership.count", "McpToken.count", "User.count" ] do
      assert_difference "Doorkeeper::Application.count" do
        response = register(params)
        assert_equal 201, response.status
        assert_equal "no-store", response["cache-control"]
        client = Doorkeeper::Application.sole
        assert_equal params.stringify_keys.merge("client_id" => client.uid), JSON.parse(response.body)
        assert_equal "https://localhost", client.issuer
        assert_equal params[:redirect_uris], client.redirect_uri.lines(chomp: true)
        assert_nil client.secret
        refute client.confidential?
        assert_nil McpToken.authenticate(client.uid)
      end
    end
  end

  test "rollback preserves registered clients and a client can be retired without grants" do
    assert_equal 201, register.status
    assert_raises(ActiveRecord::IrreversibleMigration) { CreateMcpOauthApplications.new.down }
    client = Doorkeeper::Application.sole
    assert_empty client.access_tokens
    assert_empty client.access_grants
    assert_difference("Doorkeeper::Application.count", -1) { client.destroy! }
  end

  test "read only default and separate client IDs" do
    first, second = 2.times.map { JSON.parse(register.body) }
    assert_equal "mcp:read", first.fetch("scope")
    refute_equal first.fetch("client_id"), second.fetch("client_id")
    assert_equal 2, Doorkeeper::Application.count
  end

  test "absent or mismatched origin never enables registration" do
    assert_no_difference "Doorkeeper::Application.count" do
      [ nil, "https://localhost/", "https://localhost:1234", "http://localhost", "https://www.example.com" ].each do |value|
        ENV["RELAYMILL_MCP_ORIGIN"] = value
        assert_equal 404, register.status
      end
      assert_equal 404, register(url: "http://www.example.com").status
    end
    ENV["RELAYMILL_MCP_ORIGIN"] = "http://127.0.0.1:43211"
    assert_equal 201, register(url: ENV.fetch("RELAYMILL_MCP_ORIGIN")).status
  end

  test "only bounded JSON bodies with supported public client metadata are accepted" do
    assert_no_difference "Doorkeeper::Application.count" do
      assert_equal 415, register(type: "text/plain").status
      assert_equal 413, register(raw: " " * (16.kilobytes + 1)).status
      [ "", "null", "[]", "{", '{"scope":"mcp:read","scope":"mcp:write","redirect_uris":["http://127.0.0.1/cb"]}' ].each do |raw|
        assert_equal 400, register(raw: raw).status
      end
      [ { scope: "admin" }, { scope: [] }, { scope: "" }, { scope: "mcp:read mcp:read" },
        { client_name: nil }, { client_name: "a\nb" }, { client_name: "x" * 101 },
        { grant_types: [ "implicit" ] }, { response_types: [ "token" ] }, { token_endpoint_auth_method: "client_secret_basic" } ].each do |change|
        response = register(change, ip: "192.0.2.2")
        assert_equal 400, response.status
        assert_equal "invalid_client_metadata", JSON.parse(response.body).fetch("error")
      end
    end
  end

  test "all redirects must match the native callback profile" do
    assert_no_difference "Doorkeeper::Application.count" do
      [ [], CALLBACK, [ nil ], [ CALLBACK, CALLBACK ], [ "https://example.test/cb" ], [ "http://127.0.0.1:0/cb" ],
        [ CALLBACK + "#part" ], [ "http://name@127.0.0.1/cb" ], [ CALLBACK, "custom:/cb" ],
        [ CALLBACK + "\n" ], 9.times.map { |i| CALLBACK + i.to_s } ].each do |redirects|
        response = register({ redirect_uris: redirects })
        assert_equal 400, response.status
        assert_equal "invalid_redirect_uri", JSON.parse(response.body).fetch("error")
      end
    end
  end

  test "registration capacity is separate from MCP and resets in the next period" do
    travel_to Time.current.change(sec: 58)
    12.times { assert_equal 400, register(raw: "{}").status }
    assert_equal 429, register.status
    assert_equal 401, @http.post("https://localhost/mcp", "HTTP_HOST" => "localhost", "REMOTE_ADDR" => "192.0.2.1").status
    assert_equal 201, register(ip: "192.0.2.2").status
    travel 3.seconds
    assert_equal 201, register.status
  end

  private

  def register(change = {}, raw: nil, url: "https://localhost", type: "application/json", ip: "192.0.2.1")
    @http.post("#{url}/oauth/register", "HTTP_HOST" => URI.parse(url).authority, "CONTENT_TYPE" => type, "REMOTE_ADDR" => ip,
      input: raw || JSON.generate({ redirect_uris: [ CALLBACK ] }.merge(change)))
  end
end
