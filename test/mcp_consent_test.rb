require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"
require_relative "support/mcp_consent_fixture"

class McpConsentTest < ActionDispatch::IntegrationTest
  include McpConsentFixture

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

  test "the preview only offers tools within the requested scopes and cannot issue a grant" do
    sign_in
    summary = %w[workspace_summary]
    drafts = %w[suggest_email_draft]
    review = %w[preview_broadcast_approval request_broadcast_approval]
    schedule = %w[schedule_broadcast]
    assert_no_difference [ "McpToken.count", "Doorkeeper::AccessGrant.count", "Doorkeeper::AccessToken.count" ] do
      { "mcp:read" => summary, "mcp:write" => drafts + schedule,
        "mcp:read mcp:write" => summary + drafts + review + schedule }.each do |scope, expected|
        get mcp_authorization_path, params: @fields.merge(scope:)
        assert_response :ok
        assert_select "form details.mcp-tool-preview[hidden] summary", text: /Tools for this selection/
        assert_equal expected, css_select(".mcp-tool-preview dt").map(&:text)
        assert_select ".mcp-tool-preview [name]", count: 0
        assert_select ".mcp-tool-preview dd", count: expected.size
        assert_select ".mcp-choices input[checked]", count: 0
        assert_select 'select[data-mcp-access-target="workspace"]', count: 1
        assert_select '#workspace-change[role="status"] [data-mcp-access-target="resetNotice"][hidden]',
          count: scope.include?("mcp:write") ? 1 : 0
      end
      @editor.update!(role: "viewer")
      get mcp_authorization_path, params: @fields
      assert_select ".mcp-tool-preview", count: 0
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

  test "an old browser tab explains how to reconnect without completing either pending decision" do
    sign_in
    assert_no_difference [ "Doorkeeper::AccessGrant.count", "Doorkeeper::AccessToken.count", "McpToken.count" ] do
      get mcp_authorization_path, params: @fields
      old = consent
      get mcp_authorization_path, params: @fields.merge(scope: "mcp:read")
      replacement = consent
      [ old, replacement ].each do |form|
        post mcp_authorization_path, params: form, headers: { "Accept" => "text/html" }
        assert_interrupted form, :bad_request, "en", "This request is no longer valid"
        assert_select "main p", text: /start a new connection from the original app/
      end
    end
  end

  test "a browser distinguishes a five minute request from a fifteen minute grant and explains a changed role" do
    @user.update!(locale: "zh-CN")
    sign_in
    assert_no_difference [ "Doorkeeper::AccessGrant.count", "Doorkeeper::AccessToken.count", "McpToken.count" ] do
      get mcp_authorization_path, params: @fields
      form = consent
      travel 5.minutes
      post mcp_authorization_path, params: form, headers: { "Accept" => "text/html" }
      assert_interrupted form, :bad_request, "zh-CN", "此请求已失效"
      assert_select "main p", text: /从原应用重新发起连接/
      get mcp_authorization_path, params: @fields
      assert_select "#access-limits", text: /5 分钟内.*15 分钟/
      form = consent
      @editor.update!(role: "viewer")
      post mcp_authorization_path, params: form, headers: { "Accept" => "text/html" }
      assert_interrupted form, :forbidden, "zh-CN", "当前工作区权限不足"
      assert_select "main p", text: /工作区管理员/
    end
  end

  test "non-browser consent failures keep the protocol responses" do
    sign_in
    headers = { "Accept" => "application/json" }
    get mcp_authorization_path, params: @fields
    form = consent.merge(membership_id: @viewer.id)
    post mcp_authorization_path, params: form, headers: headers
    assert_response :forbidden
    assert_empty response.body
    post mcp_authorization_path, params: form, headers: headers
    assert_response :bad_request
    assert_equal({ "error" => "invalid_request" }, response.parsed_body)
    assert_nil response.headers["Location"]
    assert_empty Doorkeeper::AccessGrant.all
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

  def assert_interrupted(form, status, locale, heading)
    assert_response status
    assert_nil response.headers["Location"]
    assert_equal "text/html", response.media_type
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "meta[name='turbo-cache-control'][content='no-cache']"
    assert_select "html[lang='#{locale}'] main h1", text: heading
    assert_select "main [role=alert]", text: /No new access|未新增授权/
    assert_select "form, main a, main button", count: 0
    [ @fields[:client_id], CALLBACK, @state, @challenge, form[:consent_id] ].each do |value|
      assert_not response.body.include?(value), "Unexpected request details on the result page"
    end
  end
end
