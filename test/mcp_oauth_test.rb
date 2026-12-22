require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"
require_relative "support/mcp_consent_fixture"
require_relative "../db/migrate/20261216000200_link_mcp_tokens_to_oauth"
require_relative "../db/migrate/20261216000400_add_broadcast_choices_to_mcp"

class McpOauthTest < ActionDispatch::IntegrationTest
  include McpConsentFixture

  setup do
    sign_in
    @http = Rack::MockRequest.new(Rails.application)
    @copy = { workspace_id: @editor.workspace_id, request_id: "studio-1", topic: "updates", subject: "Studio",
      body_markdown: "Winter workshop" }
  end

  test "the access page offers native sign-in only at the configured address outside restore review" do
    review = ENV.delete("RELAYMILL_RESTORE_REVIEW")
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    path = workspace_mcp_tokens_path(@editor.workspace)
    other = "https://other.example.test"
    assert_no_difference [ "McpToken.count", "Doorkeeper::Application.count", "Doorkeeper::AccessGrant.count" ] do
      %w[en zh-CN].each do |locale|
        @user.update!(locale:)
        @editor.update!(role: "viewer") if locale == "zh-CN"
        { ISSUER => :native_available, nil => :native_disabled, other => :native_unavailable,
          "#{ISSUER}/" => :native_unavailable }.each do |origin, key|
          ENV["RELAYMILL_MCP_ORIGIN"] = origin
          get path
          assert_response :ok
          assert_includes response.headers["Cache-Control"], "no-store"
          assert_select "#mcp-native-access", text: I18n.t!("mcp_access.#{key}", locale:), count: 1
          assert_select "form[action=?] select[name=access]", path, count: 1
          refute_includes response.body, other
          get "/.well-known/oauth-protected-resource/mcp"
          assert_response(origin == ISSUER ? :ok : :not_found)
        end

        ENV["RELAYMILL_MCP_ORIGIN"] = ISSUER
        ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
        get path
        assert_response :ok
        assert_select "#mcp-native-access", count: 0
        assert_select "#access-limits", text: I18n.t!("mcp_access.restore_limits", locale:)
        assert_select "#restore-grants", count: 1
        get "/.well-known/oauth-protected-resource/mcp"
        assert_response :not_found
        ENV.delete("RELAYMILL_RESTORE_REVIEW")
      end
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
  end

  test "the MCP challenge discovers only the configured issuer, S256 and native endpoints" do
    reply = rpc("tools/list")
    assert_equal 401, reply.status
    metadata = "/.well-known/oauth-protected-resource/mcp"
    assert_includes reply["www-authenticate"], "resource_metadata=\"#{ISSUER}#{metadata}\""
    get metadata
    assert_response :ok
    assert_equal "#{ISSUER}/mcp", response.parsed_body["resource"]
    assert_equal [ ISSUER ], response.parsed_body["authorization_servers"]
    get "/.well-known/oauth-authorization-server"
    assert_response :ok
    doc = response.parsed_body
    assert_equal ISSUER, doc["issuer"]
    assert_equal [ "S256" ], doc["code_challenge_methods_supported"]
    assert_equal [ "authorization_code" ], doc["grant_types_supported"]
    %w[authorization token registration revocation].zip(%w[authorize token register revoke]).each do |field, path|
      assert_equal "#{ISSUER}/oauth/#{path}", doc["#{field}_endpoint"]
    end
    ENV.delete("RELAYMILL_MCP_ORIGIN")
    get metadata
    assert_response :not_found
    refute_includes rpc("tools/list")["www-authenticate"], "resource_metadata"
    assert_equal 404, form("/oauth/token", {}).status
  end

  test "S256 exchange issues one hashed membership token for the registered client and resource" do
    grant
    other = register
    assert_no_difference [ "Doorkeeper::AccessToken.count", "McpToken.count" ] do
      [ { code_verifier: "short" }, { code_verifier: SecureRandom.urlsafe_base64(36) }, { resource: ISSUER },
        { redirect_uri: CALLBACK.sub("43210", "43211") }, { client_id: other }, { grant_type: "client_credentials" },
        { scope: "mcp:write" }, { code: "unknown" } ].each do |change|
        assert_equal 400, exchange(change).status
      end
      assert_equal 400, form("/oauth/token", @exchange, type: "application/json").status
      assert_equal 413, form("/oauth/token", { code: "a" * 8200 }).status
      assert_equal 400, form("/oauth/token?extra=1", @exchange).status
      assert_equal 400, form("/oauth/token", @exchange, suffix: "&code=again").status
      assert Doorkeeper::AccessGrant.sole.accessible?
    end
    obtain
    assert_equal 400, exchange.status
    assert Doorkeeper::AccessGrant.sole.revoked?
    access = Doorkeeper::AccessToken.sole
    assert_equal Digest::SHA256.hexdigest(@raw), access.token
    assert_equal [ @editor.id, @editor.workspace_id, @user.id ], [ access.membership_id, access.workspace_id, access.resource_owner_id ]
    assert_equal access, McpToken.sole.oauth_access_token
    assert_raises(ActiveRecord::IrreversibleMigration) { LinkMcpTokensToOauth.new.down }
    assert_nil McpToken.authenticate(@raw)
    assert_equal 200, rpc("initialize", protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "native", version: "1" }).status
    assert_equal %w[suggest_email_draft workspace_summary], result(rpc("tools/list"))["tools"].pluck("name").sort
    assert_equal 0, JSON.parse(result(summary)["content"].first["text"])["broadcasts"]
    assert result(summary(@viewer.workspace_id))["isError"]
    assert result(suggest(workspace_id: @viewer.workspace_id))["isError"]
    assert_difference "DraftProposal.count" do
      2.times { refute result(suggest)["isError"] }
    end
    assert_equal McpToken.sole, DraftProposal.sole.mcp_token
    assert_difference("Broadcast.count") { DraftProposal.sole.resolve!(@editor, confirm: true) }
    assert_equal 0, Delivery.count
    assert_equal 0, BroadcastApproval.count
  end

  [ true, false ].repeated_permutation(2) do |submit, schedule|
    test "fresh OAuth consent with submission #{submit} and scheduling #{schedule}" do
      choices = {}
      choices[:broadcast_submission] = "1" if submit
      choices[:broadcast_scheduling] = "1" if schedule
      grant(**choices)
      assert_equal 400, exchange(broadcast_submission: "1").status
      obtain
      [ Doorkeeper::AccessGrant.sole, Doorkeeper::AccessToken.sole, McpToken.sole ].each do |row|
        assert_equal submit, row.broadcast_submission?
        assert_equal schedule, row.broadcast_scheduling?
      end
      expected = %w[suggest_email_draft workspace_summary]
      expected += %w[preview_broadcast_approval request_broadcast_approval] if submit
      expected << "schedule_broadcast" if schedule
      assert_equal expected.sort, result(rpc("tools/list"))["tools"].pluck("name").sort
      get workspace_mcp_tokens_path(@editor.workspace)
      assert_select "li", text: /eligible count/, count: submit ? 1 : 0
      assert_select "li", text: /Schedule an approved/, count: schedule ? 1 : 0
      assert_equal expected.sort, css_select("li .mcp-tools dt").map(&:text).sort
      assert_equal 200, revoke(@fields[:client_id]).status
      assert_equal 401, rpc("tools/list").status
    end
  end

  test "retain pending and revoked operation decisions on a migration reversal" do
    grant(broadcast_submission: "1", broadcast_scheduling: "1")
    AddBroadcastChoicesToMcp.new.up
    assert Doorkeeper::AccessGrant.sole.broadcast_submission?
    assert Doorkeeper::AccessGrant.sole.broadcast_scheduling?
    assert_raises(ActiveRecord::IrreversibleMigration) { AddBroadcastChoicesToMcp.new.down }
    obtain
    access = Doorkeeper::AccessToken.sole
    access.update!(broadcast_submission: false)
    assert_equal %w[schedule_broadcast suggest_email_draft workspace_summary], result(rpc("tools/list"))["tools"].pluck("name").sort
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_select "li .mcp-operations .unavailable", "Granted, currently unavailable"
    assert_equal %w[workspace_summary suggest_email_draft schedule_broadcast], css_select("li .mcp-tools dt").map(&:text)
    assert_select "li .mcp-operations .granted", text: /Schedule an approved/
    assert_select "li .mcp-operations dd", text: /eligible count/, count: 0
    assert_equal 200, revoke(@fields[:client_id]).status
    assert_raises(ActiveRecord::IrreversibleMigration) { AddBroadcastChoicesToMcp.new.down }
  end

  test "only eligible choices appear and explicit selection requires the corresponding base access" do
    [ [ "mcp:read", 0 ], [ "mcp:write", 1 ], [ "mcp:read mcp:write", 2 ] ].each do |scope, count|
      get mcp_authorization_path, params: @fields.merge(scope: scope)
      assert_select ".mcp-choices input[type=checkbox]", count: count
      assert_select ".mcp-choices input[checked]", count: 0
      post mcp_authorization_path, params: consent.merge(broadcast_submission: count == 2 ? "true" : "1")
      assert_response :bad_request
    end
    assert_empty Doorkeeper::AccessGrant.all
    grant(scope: "mcp:write", broadcast_scheduling: "1")
    obtain
    assert_equal %w[schedule_broadcast suggest_email_draft workspace_summary], result(rpc("tools/list"))["tools"].pluck("name").sort
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_select "li strong", text: /Suggest drafts$/
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal %w[suggest_email_draft schedule_broadcast], css_select("li .mcp-tools dt").map(&:text)
    @editor.update!(role: "viewer")
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_select "li .mcp-tools dt", count: 0
    assert_select "li .mcp-tools summary", "Available tools (0)"
    assert_equal "no-store", response.headers["Cache-Control"]
    @editor.update!(role: "editor")
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_select "li strong", text: /only/, count: 0
    assert_select "li .mcp-operations .granted", text: /Schedule an approved/
  end

  test "read scope only, specific resource, exact issuer, and a short expiry" do
    grant(scope: "mcp:read", member: @viewer)
    obtain
    assert_equal 200, summary(@viewer.workspace_id).status
    refused = suggest(workspace_id: @viewer.workspace_id)
    assert_equal 403, refused.status
    assert_includes refused["www-authenticate"], "mcp:write"
    assert_includes refused["www-authenticate"], "resource_metadata"
    assert_equal 401, rpc("tools/list", {}, origin: "http://localhost").status
    ENV.delete("RELAYMILL_MCP_ORIGIN")
    assert_equal 401, rpc("tools/list").status
    ENV["RELAYMILL_MCP_ORIGIN"] = ISSUER
    assert_equal 200, rpc("tools/list").status
    travel 16.minutes
    assert_equal 401, rpc("tools/list").status
    assert_empty McpToken.active
  end

  test "revoking scheduling access from the app list keeps the workspace schedule reminder" do
    grant(scope: "mcp:write", broadcast_scheduling: "1")
    obtain
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_select "button[aria-describedby=schedule-reminder]", count: 1
    delete workspace_mcp_token_path(@editor.workspace, McpToken.sole), params: { authenticity_token: csrf }
    assert_response :see_other
    follow_redirect!
    assert_select "[role=status] #schedule-reminder", text: /does not cancel existing schedules/
    assert_select "#schedule-reminder a[href=?]", workspace_guide_path(@editor.workspace, anchor: "scheduled-broadcasts")
    assert Doorkeeper::AccessToken.sole.revoked?
    assert_equal 401, rpc("tools/list").status
    assert_empty Broadcast.all
  end

  test "restore review keeps the schedule path without disclosing even a lone hidden grant" do
    original = ENV["RELAYMILL_RESTORE_REVIEW"]
    grant(scope: "mcp:write", broadcast_scheduling: "1")
    obtain
    native = McpToken.sole
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    operations = workspace_mcp_tokens_path(@editor.workspace)
    %w[en zh-CN].each do |locale|
      @user.update!(locale:)
      get operations
      assert_response :ok
      assert_select "li .mcp-origin, button[aria-describedby=schedule-reminder]", count: 0
      assert_select "#restore-grants[tabindex='-1']", count: 1
      assert_select "#schedule-reminder a[href=?]", workspace_guide_path(@editor.workspace, anchor: "scheduled-broadcasts")
      assert_select "bdi", count: 0
      assert_not_includes response.body, native.token_digest
      assert_not_includes response.body, @raw
      assert_not_includes response.body, "Example &lt;script&gt;"
      assert_nil native.reload.revoked_at
      assert_not native.oauth_access_token.revoked?
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = original
  end

  test "the member can revoke a suggestion-only app from the workspace before saving" do
    grant(scope: "mcp:write")
    obtain
    assert_equal 403, summary.status
    refute result(suggest)["isError"]
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_response :ok
    assert_select "li", text: /Suggest drafts only/
    assert_select "#schedule-reminder", count: 0
    assert_select "bdi", "Example <script>"
    assert_not_includes response.body, @raw
    delete workspace_mcp_token_path(@editor.workspace, McpToken.sole), params: { authenticity_token: csrf }
    assert_response :see_other
    follow_redirect!
    assert_select "#schedule-reminder", count: 0
    assert Doorkeeper::AccessToken.sole.revoked?
    assert_equal 401, rpc("tools/list").status
    assert_raises(DraftProposal::Unavailable) { DraftProposal.sole.resolve!(@editor, confirm: true) }
    assert_empty Broadcast.all
  end

  test "client revocation applies to its own grant, is repeatable and preserves personal tokens" do
    grant
    obtain
    assert_equal 200, revoke(register).status
    assert_equal 200, rpc("tools/list").status
    2.times { assert_equal 200, revoke(@fields[:client_id]).status }
    assert_equal 401, rpc("tools/list").status
    assert_empty McpToken.active
    @raw = McpToken.issue!(@editor, writable: true)
    assert_equal 200, revoke(@fields[:client_id]).status
    assert_equal 200, rpc("tools/list").status
    assert_equal 1, McpToken.active.count
  end

  test "role changes apply before exchange and to each tool, and rejoining does not restore access" do
    grant
    @editor.update!(role: "viewer")
    assert_equal 400, exchange.status
    @editor.update!(role: "editor")
    obtain
    @editor.update!(role: "viewer")
    assert_equal 403, suggest.status
    assert_equal 200, summary.status
    workspace = @editor.workspace
    @editor.destroy!
    workspace.memberships.create!(user: @user, role: "admin")
    assert_equal 401, rpc("tools/list").status
    assert_empty McpToken.all
    assert_empty Doorkeeper::AccessGrant.all
    assert_empty Doorkeeper::AccessToken.all
  end

  test "each active grant identifies its own source and issue time across a restore review" do
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    grant
    obtain
    native = McpToken.authenticate_oauth(@raw)
    personal = nil
    travel 1.minute do
      raw = McpToken.issue!(@editor, writable: false) { |row| personal = row }
      TestLogAudit.watch(:personal, raw)
      { "en" => [ "Personal token", "Issued", /Check revocations since the snapshot/ ],
        "zh-CN" => [ "个人令牌", "签发时间", /核对快照后的撤销记录/ ] }.each do |locale, (source, issued, warning)|
        @user.update!(locale:)
        get workspace_mcp_tokens_path(@editor.workspace)
        assert_response :ok
        assert_select "#restore-grants", count: 0
        assert_select "li .mcp-origin", count: 2
        assert_select "li .mcp-origin bdi", text: "Example <script>", count: 1
        assert_select "li .mcp-origin script", count: 0
        [ personal, native ].each do |token|
          entry = css_select("li").find { |item| item.at_css("strong").text.start_with?("##{token.id} ·") }
          origin = entry.at_css(".mcp-origin")
          assert_includes origin.text, token == personal ? source : "OAuth"
          assert_includes origin.text, issued
          start = token.oauth_access_token&.created_at || token.created_at
          assert_equal [ start, token.expires_at ].map { |t| t.utc.iso8601 }, entry.css("time").map { |t| t["datetime"] }
          assert_equal start.utc.to_s, origin.at_css("time").text
        end
        assert [ raw, @raw, native.token_digest, personal.token_digest ].none? { |value| response.body.include?(value) }

        ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
        get workspace_mcp_tokens_path(@editor.workspace)
        assert_select "#restore-grants", text: warning
        assert_select "li .mcp-origin", count: 1
        assert_select "li .mcp-origin bdi", count: 0
        assert_select "li .mcp-origin time[datetime=?]", personal.created_at.utc.iso8601
        ENV.delete("RELAYMILL_RESTORE_REVIEW")
      end
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
  end

  test "restore review keeps only personal counts and suggestions while a dispatch pause preserves native access" do
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    grant(broadcast_submission: "1", broadcast_scheduling: "1")
    obtain
    native = @raw
    personal = McpToken.issue!(@editor, writable: true, broadcast_submission: true, broadcast_scheduling: true)
    TestLogAudit.watch(:personal, personal)
    base = %w[suggest_email_draft workspace_summary]
    all = (base + %w[preview_broadcast_approval request_broadcast_approval schedule_broadcast]).sort
    assert_equal all, result(rpc("tools/list"))["tools"].pluck("name").sort

    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    assert_equal 401, rpc("tools/list").status
    assert_equal 401, summary.status
    assert_equal 401, suggest.status
    @raw = personal
    assert_equal base, result(rpc("tools/list"))["tools"].pluck("name").sort
    assert_equal 0, JSON.parse(result(summary)["content"].sole["text"])["broadcasts"]
    assert_difference "DraftProposal.count" do
      refute result(suggest)["isError"]
    end
    assert_equal McpToken.authenticate(personal), DraftProposal.sole.mcp_token
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_response :ok
    assert_select "li .profile-context bdi", count: 0
    assert_equal base, css_select("li .mcp-tools dt").map(&:text).sort
    assert_select "li .mcp-operations .unavailable", count: 2
    assert_select "#access-limits", /Personal tokens.*Native app access .*unavailable/

    ENV.delete("RELAYMILL_RESTORE_REVIEW")
    [ personal, native ].each do |credential|
      @raw = credential
      assert_equal all, result(rpc("tools/list"))["tools"].pluck("name").sort
    end
    get workspace_mcp_tokens_path(@editor.workspace)
    assert_select "li .profile-context bdi", count: 1
    assert_select "li .mcp-operations .granted", count: 4
    assert_equal 0, Broadcast.count
    assert_equal 0, BroadcastApproval.count
    assert_equal 0, Delivery.count
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
  end

  test "expired grants and review copies cannot issue credentials" do
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    grant
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    assert_equal 404, exchange.status
    get "/.well-known/oauth-authorization-server"
    assert_response :not_found
    get mcp_authorization_path, params: @fields
    assert_response :not_found
    ENV.delete("RELAYMILL_RESTORE_REVIEW")
    travel 11.minutes
    assert_equal 400, exchange.status
    assert_empty Doorkeeper::AccessToken.all
    assert_empty McpToken.all
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "retiring the registration invalidates a pending personal suggestion" do
    grant
    obtain
    refute result(suggest)["isError"]
    Doorkeeper::Application.sole.destroy!
    assert_empty McpToken.active
    assert_equal 401, rpc("tools/list").status
    assert_raises(DraftProposal::Unavailable) { DraftProposal.sole.resolve!(@editor, confirm: true) }
  end

  test "token requests cannot exhaust the separate revocation budget" do
    travel_to Time.current.change(sec: 52)
    60.times { assert_equal 400, form("/oauth/token", {}).status }
    assert_equal 429, form("/oauth/token", {}).status
    assert_equal 400, form("/oauth/revoke", {}).status
    travel 10.seconds
    assert_equal 400, form("/oauth/token", {}).status
  end

  private

  def grant(scope: "mcp:read mcp:write", member: @editor, **choices)
    get mcp_authorization_path, params: @fields.merge(scope: scope)
    assert_response :ok
    post mcp_authorization_path, params: consent.merge(choices, membership_id: member.id)
    assert_response :see_other
    code = returned.fetch("code")
    TestLogAudit.watch(:oauth_code, code)
    @exchange = @fields.slice(:client_id, :resource, :redirect_uri).merge(code: code, grant_type: "authorization_code", code_verifier: @verifier)
  end

  def form(path, data, type: "application/x-www-form-urlencoded", suffix: "")
    @http.post(ISSUER + path, "HTTP_HOST" => "localhost", "CONTENT_TYPE" => type, "REMOTE_ADDR" => "192.0.2.1",
      input: URI.encode_www_form(data) + suffix)
  end

  def exchange(change = {})
    form("/oauth/token", @exchange.merge(change))
  end

  def obtain
    reply = exchange
    assert_equal 200, reply.status
    assert_equal "no-store", reply["cache-control"]
    body = JSON.parse(reply.body)
    @raw = body.fetch("access_token")
    TestLogAudit.watch(:oauth_access, @raw)
    assert_in_delta 900, body.fetch("expires_in"), 2
    assert_nil body["refresh_token"]
    assert_equal Doorkeeper::AccessGrant.sole.scopes.to_s, body["scope"]
  end

  def revoke(client)
    form("/oauth/revoke", { token: @raw, client_id: client })
  end

  def rpc(method, values = nil, origin: ISSUER, **arguments)
    headers = { "HTTP_ACCEPT" => "application/json, text/event-stream", "CONTENT_TYPE" => "application/json",
      "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25", "HTTP_HOST" => "localhost", "REMOTE_ADDR" => "192.0.2.1" }
    headers["HTTP_AUTHORIZATION"] = "Bearer #{@raw}" if @raw
    @http.post(origin + "/mcp", headers.merge(input: JSON.generate(jsonrpc: "2.0", method: method, id: 1, params: values || arguments)))
  end

  def summary(workspace = @editor.workspace_id)
    rpc("tools/call", name: "workspace_summary", arguments: { workspace_id: workspace })
  end

  def suggest(change = {})
    rpc("tools/call", name: "suggest_email_draft", arguments: @copy.merge(change))
  end

  def result(reply)
    assert_equal 200, reply.status
    JSON.parse(reply.body).fetch("result")
  end
end
