require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class McpConsentTest < ActionDispatch::IntegrationTest
  ISSUER = "https://localhost"
  CALLBACK = "http://127.0.0.1:43210/callback?native=1"

  setup do
    @origin = ENV["RELAYMILL_MCP_ORIGIN"]
    ENV["RELAYMILL_MCP_ORIGIN"] = ISSUER
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "oauth-#{SecureRandom.hex(8)}"
    host! "localhost"
    https!
    @password = SecureRandom.hex(18)
    @user = User.create!(email_address: "consent@example.test", password: @password)
    @editor = Workspace.create!(name: "Studio").memberships.create!(user: @user, role: "editor")
    @viewer = Workspace.create!(name: "Gallery").memberships.create!(user: @user, role: "viewer")
    @verifier = SecureRandom.urlsafe_base64(36)
    @state = SecureRandom.urlsafe_base64
    @challenge = Doorkeeper::AccessGrant.generate_code_challenge(@verifier)
    TestLogAudit.watch(:oauth_request, @state, @challenge, @verifier)
    @fields = { client_id: register, response_type: "code", redirect_uri: CALLBACK, scope: "mcp:read mcp:write",
      resource: "#{ISSUER}/mcp", code_challenge: @challenge, code_challenge_method: "S256", state: @state }
  end

  teardown do
    ENV["RELAYMILL_MCP_ORIGIN"] = @origin
    Rack::Attack.cache.prefix = @prefix
  end

  test "sign in returns to explicit member consent and the callback carries a single use grant" do
    get mcp_authorization_path, params: @fields
    assert_redirected_to new_session_path
    follow_redirect!
    login
    assert_response :see_other
    follow_redirect!
    assert_response :ok
    assert_select "h1", "Review MCP access"
    assert_select "main script", count: 0
    assert_select "select[required] option", count: 2
    assert_select "option[value='#{@editor.id}']", text: /Studio/
    assert_select "option[value='#{@viewer.id}']", count: 0
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal "same-origin", response.headers["Referrer-Policy"]
    assert_equal "DENY", response.headers["X-Frame-Options"]
    decision = consent
    assert_no_difference [ "McpToken.count", "Doorkeeper::AccessToken.count", "DraftProposal.count" ] do
      assert_difference "Doorkeeper::AccessGrant.count" do
        post mcp_authorization_path, params: decision.merge(redirect_uri: "http://127.0.0.1:8888/", scope: "admin")
        assert_response :see_other
        result = returned
        assert_equal @state, result["state"]
        assert_equal ISSUER, result["iss"]
        TestLogAudit.watch(:oauth_code, result.fetch("code"))
        grant = Doorkeeper::AccessGrant.by_token(result.fetch("code"))
        assert grant.accessible?
        refute_equal result["code"], grant.token
        assert_equal [ @editor.workspace_id, @editor.id, @user.id ], [ grant.workspace_id, grant.membership_id, grant.resource_owner_id ]
        assert_equal @fields[:resource], grant.resource
        assert_equal @challenge, grant.code_challenge
        assert_equal @fields[:scope], grant.scopes.to_s
      end
      post mcp_authorization_path, params: decision
      assert_response :bad_request
    end
  end

  test "Chinese denial can be completed with no workspace selected" do
    @user.update!(locale: "zh-CN")
    sign_in
    get mcp_authorization_path, params: @fields.except(:scope)
    assert_response :ok
    assert_select "html[lang='zh-CN'] h1", "确认 MCP 访问权限"
    assert_select "li", count: 1, text: /查看联系人/
    assert_select "option[value='#{@viewer.id}']", text: /Gallery/
    assert_select "button[value=deny][formnovalidate]"
    assert_no_difference "Doorkeeper::AccessGrant.count" do
      post mcp_authorization_path, params: consent.merge(decision: "deny", membership_id: "")
      assert_response :see_other
      assert_equal({ "native" => "1", "error" => "access_denied", "state" => @state, "iss" => ISSUER }, returned)
    end
  end

  test "a viewer cannot grant write access and a prior role cannot be reused" do
    other = User.create!(email_address: "second@example.test", password: SecureRandom.hex(18))
    other_member = @viewer.workspace.memberships.create!(role: "admin", user: other)
    sign_in
    assert_no_difference "Doorkeeper::AccessGrant.count" do
      [ other_member.id, @viewer.id, @editor.id ].each do |id|
        get mcp_authorization_path, params: @fields
        assert_response :ok
        @editor.update!(role: "viewer") if id == @editor.id
        post mcp_authorization_path, params: consent.merge(membership_id: id)
        assert_response :forbidden
      end
      get mcp_authorization_path, params: @fields
      assert_select "button[value=allow]", count: 0
      assert_select "button[value=deny]", count: 1
    end
  end

  test "only the latest live consent can be submitted while the same client is registered" do
    sign_in
    assert_no_difference "Doorkeeper::AccessGrant.count" do
      get mcp_authorization_path, params: @fields
      prior = consent
      get mcp_authorization_path, params: @fields.merge(scope: "mcp:read")
      post mcp_authorization_path, params: prior
      assert_response :bad_request
      get mcp_authorization_path, params: @fields
      travel 6.minutes
      post mcp_authorization_path, params: consent
      assert_response :bad_request
      get mcp_authorization_path, params: @fields
      Doorkeeper::Application.sole.destroy!
      post mcp_authorization_path, params: consent
      assert_response :bad_request
    end
  end

  test "exact origin, callback, client, resource, scope and S256 are required before consent" do
    sign_in
    limited = register("mcp:read")
    [ { response_type: "token" }, { code_challenge_method: "plain" }, { code_challenge: "short" },
      { scope: "mcp:read mcp:read" }, { scope: "other" }, { state: "x" * 257 }, { client_id: limited },
      { resource: ISSUER }, { redirect_uri: CALLBACK.sub("43210", "43211") }, { redirect_uri: CALLBACK + "&other=2" },
      { workspace_id: @editor.workspace_id }, { client_id: "unknown" } ].each do |change|
      get mcp_authorization_path, params: @fields.merge(change)
      assert_response :bad_request
      assert_nil response.headers["Location"]
    end
    get mcp_authorization_path + "?" + @fields.to_query + "&scope=mcp%3Aread"
    assert_response :bad_request
    ENV.delete("RELAYMILL_MCP_ORIGIN")
    get mcp_authorization_path, params: @fields
    assert_response :not_found
  end

  private

  def register(scopes = "mcp:read mcp:write")
    post "/oauth/register", as: :json, params: { client_name: "Example <script>", scope: scopes, redirect_uris: [ CALLBACK ] }
    assert_response :created
    response.parsed_body.fetch("client_id")
  end

  def sign_in
    get new_session_path
    login
    assert_redirected_to root_path
  end

  def login
    post session_path, params: { authenticity_token: csrf, email_address: @user.email_address, password: @password }
  end

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def consent
    id = css_select("input[name=consent_id]").first["value"]
    TestLogAudit.watch(:oauth_consent, id)
    { authenticity_token: csrf, consent_id: id, decision: "allow", membership_id: @editor.id }
  end

  def returned
    uri = URI.parse(response.headers.fetch("Location"))
    assert_equal "http://127.0.0.1:43210", uri.origin
    assert_equal "/callback", uri.path
    URI.decode_www_form(uri.query).to_h
  end
end
