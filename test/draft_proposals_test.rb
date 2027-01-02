require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/model_dns"

class DraftProposalsTest < ActionDispatch::IntegrationTest
  module FixtureSource
    def self.draft_source_link(workspace_id, locale)
      return unless Thread.current[:draft_fixture]

      RelayMill::Connectors::DraftSources::Link.new(locale == "zh-CN" ? "素材" : "Materials", Thread.current[:draft_fixture][:path])
    end

    def self.draft_material(workspace_id, reference)
      Thread.current[:draft_fixture][:material] if reference == "item" && Thread.current[:draft_fixture]
    end
  end

  setup do
    host! "localhost"
    @workspace = Workspace.create!(name: "Aster")
    @password = SecureRandom.hex(18)
    @user = User.create!(email_address: "agent-writer@example.test", password: @password)
    @member = @workspace.memberships.create!(user: @user, role: "editor")
    @tokens = workspace_mcp_tokens_path(@workspace)
    @suggestions = workspace_draft_proposals_path(@workspace)
    @args = { workspace_id: @workspace.id, subject: "December news", topic: "updates",
      body_markdown: "Hello {{ contact.name }} <b>reader</b>", request_id: "news01" }
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: csrf }
    get @tokens
    assert_response :ok
    @csrf = csrf
    @client = Rack::MockRequest.new(Rails.application)
  end

  test "built in skills are static bilingual downloads even for a viewer without a token" do
    @member.update!(role: "viewer")
    assert_no_difference [ "McpToken.count", "DraftProposal.count", "Broadcast.count" ] do
      [ [ "en", "Check the audience" ], [ "zh-CN", "核对受众人数" ] ].each do |locale, title|
        @user.update!(locale:)
        get @tokens
        links = css_select("#assistant-skills a[download]")
        assert_equal 4, links.size
        assert_includes links.first.text, title
        assert_select "#assistant-skills [name]", count: 0
        assert_select ".mcp-tool-preview dt", count: 1, text: "workspace_summary"
        names = %w[relaymill-audience relaymill-draft relaymill-segment relaymill-recap]
        names.zip(links).each do |name, link|
          assert_equal workspace_mcp_skill_path(@workspace, name), link["href"]
          get link["href"]
          assert_response :ok
          assert_equal "text/markdown", response.media_type
          assert_includes response.headers.fetch("Cache-Control"), "no-store"
          assert_match(/attachment;.*filename="SKILL.md"/, response.headers.fetch("Content-Disposition"))
          assert_equal RelayMill::Skills::Registry.fetch(name), response.body
          assert_not_includes response.body, @user.email_address
          assert_not_includes response.body, @workspace.name
        end
      end
    end
  end

  test "built in skills exclude foreign workspaces and arbitrary registry entries" do
    assert_select "#assistant-skills", count: 1
    other = Workspace.create!(name: "Other")
    get workspace_mcp_skill_path(other, "relaymill-draft")
    assert_response :not_found
    RelayMill::Skills::Registry.register("custom-private", "private extension")
    %w[custom-private unknown].each do |key|
      get workspace_mcp_skill_path(@workspace, key)
      assert_response :not_found
      assert_not_includes response.body, "private extension"
    end
  end

  test "the tool preview offers only eligible personal choices before issuing a token" do
    assert_no_difference "McpToken.count" do
      preview = -> { css_select(".mcp-tool-preview dt").map(&:text) }
      assert_equal %w[workspace_summary suggest_email_draft preview_broadcast_approval
        request_broadcast_approval schedule_broadcast], preview.call
      assert_select ".mcp-tool-preview [name]", count: 0
      @member.update!(role: "viewer")
      get @tokens
      assert_equal %w[workspace_summary], preview.call
    end
  end

  test "personal access requires fresh independent choices and a writable role" do
    assert_select ".mcp-choices input[type=checkbox]", count: 2
    assert_select ".mcp-choices input[checked]", count: 0
    [ false, true ].repeated_permutation(2) do |submit, schedule|
      form = { access: "write", authenticity_token: @csrf }
      form[:broadcast_submission] = "1" if submit
      form[:broadcast_scheduling] = "1" if schedule
      post @tokens, params: form
      assert_response :created
      token = McpToken.authenticate(css_select("code").first.text)
      assert_select ".mcp-issued bdi", @workspace.name
      assert_select ".mcp-issued strong", text: /##{token.id} · Read counts and suggest drafts/
      assert_equal token.created_at.utc.iso8601, css_select(".mcp-issued .mcp-origin time").first&.[]("datetime")
      assert_select ".mcp-issued time[datetime=?]", token.expires_at.utc.iso8601
      assert_select ".mcp-operations .granted", count: [ submit, schedule ].count(true)
      assert_select ".mcp-operations .not-granted", count: [ submit, schedule ].count(false)
      assert_select ".mcp-operations dd", text: /eligible count/, count: submit ? 1 : 0
      assert_select ".mcp-operations dd", text: /Schedule an approved/, count: schedule ? 1 : 0
      assert_select ".mcp-issued .profile-impact", count: schedule ? 1 : 0
      if schedule
        assert_select ".mcp-issued .profile-impact", text: /only for a future time.*a person must confirm in the web app/
        assert_select ".mcp-issued .profile-impact", text: /Revoking access does not cancel an existing schedule/
      end
      assert_equal submit, token.broadcast_allowed?(:submit)
      assert_equal schedule, token.broadcast_allowed?(:schedule)
      assert_equal false, token.broadcast_allowed?(:approve)
      expected = %w[workspace_summary suggest_email_draft]
      expected += %w[preview_broadcast_approval request_broadcast_approval] if submit
      expected << "schedule_broadcast" if schedule
      assert_equal expected, css_select(".mcp-issued .mcp-tools dt").map(&:text)
      assert_select ".mcp-tools summary", "Available tools (#{expected.size})"
      assert_select ".mcp-tools dd", count: expected.size
    end
    assert_no_difference "McpToken.count" do
      [ { access: "read", broadcast_submission: "1" }, { access: "read", broadcast_scheduling: "1" },
        { access: "write", broadcast_scheduling: "true" } ].each do |form|
        post @tokens, params: form.merge(authenticity_token: @csrf)
        assert_redirected_to @tokens
      end
      @member.update!(role: "viewer")
      get @tokens
      assert_select ".mcp-choices", count: 0
      assert_select "li", text: /suspends write permissions/, count: 4
      assert_equal [ "workspace_summary" ] * 4, css_select("li .mcp-tools dt").map(&:text)
      assert McpToken.all.none? { |token| token.broadcast_allowed?(:submit) || token.broadcast_allowed?(:schedule) }
      post @tokens, params: { access: "write", broadcast_scheduling: "1", authenticity_token: @csrf }
      assert_response :not_found
    end
  end

  test "the token is shown once, scoped and immediately revocable" do
    post @tokens, params: { access: "read", authenticity_token: @csrf }
    assert_response :created
    assert_includes response.headers["Cache-Control"], "no-store"
    @raw = css_select("code").first.text
    token = McpToken.find_by!(membership: @member)
    assert_equal Digest::SHA256.hexdigest(@raw), token.token_digest
    get @tokens
    assert_not_includes response.body, @raw
    assert_equal 200, rpc("initialize", protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "local", version: "1" }).status
    assert_equal %w[suggest_email_draft workspace_summary], result(rpc("tools/list"))["tools"].pluck("name").sort
    @workspace.contacts.create!(email: "never-share@example.test")
    own = tool("workspace_summary", workspace_id: @workspace.id)
    assert_equal({ "contacts" => 1, "broadcasts" => 0, "segments" => 0 }, JSON.parse(content(own)))
    assert_not_includes own.body, "never-share"
    assert_equal 403, tool("suggest_email_draft", @args).status
    assert_equal 0, DraftProposal.where(user: @user).count
    delete workspace_mcp_token_path(@workspace, token), params: { authenticity_token: @csrf }
    assert_response :see_other
    assert_equal 401, rpc("tools/list").status
  end

  test "MCP access describes the effective workspace role after a role change" do
    McpToken.issue!(@member, writable: true, broadcast_scheduling: true)
    @member.update!(role: "viewer")
    get @tokens
    assert_response :ok
    assert_select "main", text: /Read and suggest/, count: 0
    assert_select "select[name=access] option", count: 1, text: "Read counts"
    assert_select "li", text: /Read counts only/
    assert_select "li .mcp-operations .unavailable", "Granted, currently unavailable"
    assert_select "li .mcp-operations .not-granted", "Not granted"
    assert_select "li .mcp-operations .granted", count: 0
    @user.update!(locale: "zh-CN")
    get @tokens
    assert_select "html[lang='zh-CN'] main[lang='zh-CN'] h1", "MCP 访问"
    assert_select "li", text: /仅查看数量/
    assert_select "li", text: /当前角色/
    assert_select "li .mcp-operations .unavailable", "已授权，当前不可用"
    assert_select "li .mcp-tools summary", "可调用的工具（1）"
    assert_select "li .mcp-tools dd", "查看联系人、分群和广播数量"
    assert_select "select[name=access] option[value=write]", count: 0
    @member.update!(role: "editor")
    get @tokens
    assert_select "li", text: /查看数量并提出草稿建议/
    assert_select "li", text: /当前角色/, count: 0
    assert_select "li .mcp-operations .granted", text: /已授权 · 按已保存的时间为已批准的广播排期/
    assert_select "li .mcp-operations .not-granted", "未授权"
    assert_equal %w[workspace_summary suggest_email_draft schedule_broadcast], css_select("li .mcp-tools dt").map(&:text)
    assert_select "select[name=access] option[value=write]", "查看数量并提出草稿建议"
  end

  test "the restored access page explains unavailable operations and local revocation in both languages" do
    original = ENV["RELAYMILL_RESTORE_REVIEW"]
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    McpToken.issue!(@member, writable: true, broadcast_submission: true, broadcast_scheduling: true)
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    {
      "en" => [ /cannot submit broadcasts for review or schedule them/, /Revoking a token here affects only this copy/ ],
      "zh-CN" => [ /不能提审或排期/, /在这里撤销令牌只对当前副本生效/ ]
    }.each do |locale, messages|
      @user.update!(locale:)
      get @tokens
      assert_response :ok
      assert_select ".restore-review", count: 1
      assert_equal %w[workspace_summary suggest_email_draft], css_select(".mcp-tool-preview dt").map(&:text)
      messages.each { |text| assert_select "#access-limits", text: }
      assert_select "select[name=access][aria-describedby=access-limits] option[value=read]", count: 1
      assert_select ".mcp-choices", count: 0
      assert_select ".mcp-operations .unavailable", count: 2
      assert_equal %w[workspace_summary suggest_email_draft], css_select("li .mcp-tools dt").map(&:text)
      assert_select ".mcp-operations .granted", count: 0
      assert_select "#schedule-reminder", count: 1
    end

    ENV.delete("RELAYMILL_RESTORE_REVIEW")
    get @tokens
    assert_select ".restore-review", count: 0
    assert_select "#access-limits", text: I18n.t("mcp_access.limits", locale: "zh-CN")
    assert_select ".mcp-choices input[type=checkbox]", count: 2
    assert_select ".mcp-operations .granted", count: 2
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = original
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
  end

  test "the personal access pages keep the workspace language and show the next step" do
    @user.update!(locale: "zh-CN")
    get @tokens
    assert_select "html[lang='zh-CN'] title", "MCP 访问 · RelayMill"
    assert_select "label[for=access]", "令牌权限"
    assert_select "p", text: /暂无有效令牌/
    assert_select "p", text: /不能审批或发送/
    post @tokens, params: { access: "read", authenticity_token: csrf }
    assert_response :created
    assert_select "html[lang='zh-CN'] h1", "请立即保存令牌"
    assert_select ".mcp-issued .not-granted", count: 2, text: "未授权"
    assert_select ".mcp-issued strong", text: /仅查看数量/
    assert_select "a[href=?]", @tokens, "返回 MCP 访问"
    assert_includes response.headers["Cache-Control"], "no-store"
    get @tokens
    assert_select "time[datetime]", text: /UTC/
    assert_select "button", text: /撤销令牌/
    delete workspace_mcp_token_path(@workspace, McpToken.find_by!(membership: @member)), params: { authenticity_token: csrf }
    follow_redirect!
    assert_select "p[role=status]", text: /已撤销/
    assert_select "p", text: /暂无有效令牌/
  end

  test "personal review is isolated and saves one unaddressed draft" do
    @raw = McpToken.issue!(@member, writable: true)
    other = Workspace.create!(name: "Hidden")
    @user.memberships.create!(workspace: other, role: "admin")
    assert result(tool("workspace_summary", workspace_id: other.id))["isError"]
    assert result(tool("suggest_email_draft", @args.merge(workspace_id: other.id)))["isError"]
    assert result(tool("suggest_email_draft", @args.merge(body_markdown: "{{ user.secret }}")))["isError"]
    assert_no_difference [ "Broadcast.count", "BroadcastApproval.count", "Delivery.count" ] do
      first = content(tool("suggest_email_draft", @args))
      assert_equal first, content(tool("suggest_email_draft", @args))
      assert result(tool("suggest_email_draft", @args.merge(subject: "Replacement")))["isError"]
    end
    proposal = DraftProposal.where(user: @user).sole
    assert proposal.encrypted_attribute?(:body_markdown)
    get @suggestions
    assert_select "article h3", "December news"
    assert_select "article b", count: 0
    path = confirm_workspace_draft_proposal_path(@workspace, proposal)
    post confirm_workspace_draft_proposal_path(other, proposal), params: { authenticity_token: @csrf }
    assert_response :not_found
    post path, params: { authenticity_token: @csrf, subject: "Forged" }
    assert_response :see_other
    draft = @workspace.broadcasts.sole
    assert_equal @args[:subject], draft.subject
    assert_equal @user, proposal.reload.user
    assert_equal draft, proposal.broadcast
    assert proposal.confirmed_at
    assert_nil draft.channel_account
    assert_nil draft.scheduled_at
    assert_empty draft.broadcast_recipients
    assert_empty draft.broadcast_approvals
    post path, params: { authenticity_token: @csrf }
    assert_response :conflict
    assert_equal 1, @workspace.broadcasts.count
  end

  test "confirmation checks current role and credential despite a cached page" do
    @raw = McpToken.issue!(@member, writable: true)
    content(tool("suggest_email_draft", @args))
    proposal = DraftProposal.where(user: @user).sole
    path = confirm_workspace_draft_proposal_path(@workspace, proposal)
    @member.update!(role: "viewer")
    assert_equal 403, tool("suggest_email_draft", @args).status
    post path, params: { authenticity_token: @csrf }
    assert_response :forbidden
    @member.update!(role: "editor")
    @user.update!(locale: "zh-CN")
    proposal.mcp_token.revoke!
    post path, params: { authenticity_token: @csrf }
    assert_response :conflict
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "[role=alert]", text: /未保存草稿/
    assert_select "article h3", "December news"
    assert_select "article p", text: /原 MCP 授权/
    assert_select "article button", text: "保存为草稿", count: 0
    assert_select "article button", text: "丢弃"
    assert_empty @workspace.broadcasts
    post discard_workspace_draft_proposal_path(@workspace, proposal), params: { authenticity_token: @csrf }
    assert_response :see_other
    assert proposal.reload.discarded_at
  end

  test "an expired grant leaves its suggestion readable without blocking other sources or a new grant" do
    token = McpToken.authenticate(McpToken.issue!(@member, writable: true))
    old = DraftProposal.suggest!(@member, source: "mcp", token:, **@args.except(:workspace_id))
    get @suggestions
    assert_select "article button", text: "Save as draft", count: 1
    travel_to(token.expires_at, with_usec: true) do
      replacement = McpToken.authenticate(McpToken.issue!(@member, writable: true))
      fresh = DraftProposal.suggest!(@member, source: "mcp", token: replacement, **@args.except(:workspace_id))
      manual = DraftProposal.suggest!(@member, source: "openai", **@args.except(:workspace_id, :request_id))
      get @suggestions
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_select "article h3", text: "December news", count: 3
      assert_select "article button", text: "Discard", count: 3
      assert_select "article button", text: "Save as draft", count: 2
      assert_select "article p", text: /original MCP grant/, count: 1
      assert_select "article form[action=?]", confirm_workspace_draft_proposal_path(@workspace, old), count: 0
      [ fresh, manual ].each do |proposal|
        assert_select "article form[action=?]", confirm_workspace_draft_proposal_path(@workspace, proposal)
      end
      post confirm_workspace_draft_proposal_path(@workspace, old), params: { authenticity_token: @csrf }
      assert_response :conflict
      assert_select "[role=alert]", text: /No draft was saved/
      assert_select "article button", text: "Save as draft", count: 2
      assert_empty @workspace.broadcasts
      post confirm_workspace_draft_proposal_path(@workspace, fresh), params: { authenticity_token: @csrf }
      assert_response :see_other
      assert_equal @workspace.broadcasts.sole, fresh.reload.broadcast
      assert_nil old.reload.confirmed_at
    end
  end

  test "expiry, removal and a new membership do not grant access with an old credential" do
    @raw = McpToken.issue!(@member, writable: true)
    content(tool("suggest_email_draft", @args))
    assert_raises(ActiveRecord::InvalidForeignKey) { @member.update!(workspace: Workspace.create!(name: "Unrelated")) }
    @member.reload
    travel 31.days do
      assert_equal 401, rpc("tools/list").status
    end
    @member.destroy!
    @user.memberships.create!(workspace: @workspace, role: "admin")
    assert_equal 401, rpc("tools/list").status
    get @suggestions
    assert_select "article", count: 0
    @raw = "invalid"
    assert_equal 401, rpc("tools/list").status
  end

  test "review external material locally in either language without sending or accepting markup" do
    with_material do |fixture|
      get root_path
      assert_select "a[href='/library']", text: "Materials"
      get @suggestions, params: @source
      assert_response :success
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_select "#draft-source h2", "External title"
      assert_select "#draft-source script", count: 0
      assert_select "#draft-source details", text: /raw notes/
      assert_select "#suggestion_brief", count: 0
      @user.update!(locale: "zh-CN")
      @workspace.configure_model!(provider: "openai", model: "first", api_key: SecureRandom.hex(16))
      get @suggestions, params: @source
      assert_select "html[lang=zh-CN]"
      assert_select "#suggestion_language option[selected][value=zh-CN]"
      assert_equal fixture[:material].brief, css_select("#suggestion_brief").sole.text.delete_prefix("\n")
      assert_select "a[href='/library']", text: "素材"
      fixture[:material] = fixture[:material].with(brief: "a" * 4000 + "ending")
      get @suggestions, params: @source
      assert_select "#draft-source details", text: /ending/
      assert_empty css_select("#suggestion_brief").sole.text.strip
      fixture[:path] = "//outside.example"
      get root_path
      assert_select "a", text: "素材", count: 0
    end
  end

  test "old or mismatched sources and demotion cannot request model work" do
    with_material do |fixture|
      setting = @workspace.configure_model!(provider: "openai", model: "first", api_key: SecureRandom.hex(16))
      get @suggestions, params: @source
      input = @source.merge(brief: "Edited", language: "en", topic: "news", revision: setting.cache_key_with_version,
        material_revision: css_select("#suggestion_material_revision").sole["value"])
      previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
      begin
        ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
        post @suggestions, params: { authenticity_token: @csrf, suggestion: input }
        assert_response :conflict
        get @suggestions, params: @source
        assert_select "#suggestion_brief", count: 0
      ensure
        ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
      end
      fixture[:material] = fixture[:material].with(revision: "replaced")
      post @suggestions, params: { authenticity_token: @csrf, suggestion: input }
      assert_response :conflict
      fixture[:material] = fixture[:material].with(workspace_id: -1)
      post @suggestions, params: { authenticity_token: @csrf, suggestion: input }
      assert_response :not_found
      [ @source, @source.merge(connector: "missing"), @source.merge(material: "bad/path") ].each do |params|
        get @suggestions, params: params
        assert_response :not_found
      end
      @member.update!(role: "viewer")
      get root_path
      assert_select "a[href='/library']", count: 0
      get @suggestions, params: @source
      assert_response :forbidden
      post @suggestions, params: { authenticity_token: @csrf, suggestion: input }
      assert_response :forbidden
    end
  end

  test "a stale model selection cannot send the brief to a different provider" do
    @workspace.configure_model!(provider: "openai", model: "first", api_key: SecureRandom.hex(16))
    get @suggestions
    revision = css_select("#suggestion_revision").first["value"]
    @workspace.configure_model!(provider: "anthropic", model: "second", api_key: SecureRandom.hex(16))
    @workspace.select_model!("anthropic")
    post @suggestions, params: { authenticity_token: csrf,
      suggestion: { brief: "News", topic: "notes", revision: revision, language: "en" } }
    assert_response :conflict
    assert_empty DraftProposal.where(user: @user)
  end

  private

  def with_material
    RelayMill::Connectors::Registry.register(:fixture, FixtureSource)
    @source = { connector: "fixture", material: "item" }
    material = RelayMill::Connectors::DraftSources::Material.new(@workspace.id, "External title", "<script>raw notes</script>", "version")
    Thread.current[:draft_fixture] = { path: "/library", material: material }
    assert_no_difference %w[DraftProposal.count Broadcast.count Delivery.count] do
      yield Thread.current[:draft_fixture]
    end
    WebMock.assert_not_requested(:any, /.*/)
  ensure
    Thread.current[:draft_fixture] = nil
  end

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def rpc(method, params = {})
    @client.post("http://localhost/mcp", "HTTP_HOST" => "localhost",
      "HTTP_ACCEPT" => "application/json, text/event-stream", "CONTENT_TYPE" => "application/json",
      "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25", "HTTP_AUTHORIZATION" => "Bearer #{@raw}",
      input: JSON.generate(jsonrpc: "2.0", method: method, id: 1, params: params))
  end

  def tool(name, arguments)
    rpc("tools/call", name: name, arguments: arguments)
  end

  def result(reply)
    assert_equal 200, reply.status
    JSON.parse(reply.body).fetch("result")
  end

  def content(reply)
    value = result(reply)
    assert_not value["isError"]
    value.fetch("content").first.fetch("text")
  end
end

class DraftWriterTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  include WebMock::API

  test "only explicit copy and language are passed to the two model presets" do
    %w[openai anthropic].each do |provider|
      key = SecureRandom.hex(20)
      setting = LlmSetting.new(provider: provider, api_key: key, model: "synthetic")
      openai = provider == "openai"
      url = openai ? "https://api.openai.com/v1/chat/completions" : "https://api.anthropic.com/v1/messages"
      message = "新闻\n\n冬季开课"
      payload = openai ? { choices: [ { message: { content: message } } ] } : { content: [ { type: "text", text: message } ] }
      captured = nil
      stub_request(:post, url).to_return do |request|
        captured = JSON.parse(request.body)
        { status: 200, body: payload.to_json, headers: { "Content-Type" => "application/json" } }
      end
      assert_equal({ subject: "新闻", body_markdown: "冬季开课" }, DraftWriter.call(setting, language: "zh-CN", brief: "Winter class"))
      assert_equal %w[max_tokens messages model], captured.except("system").keys.sort
      instructions = openai ? captured["messages"].shift.fetch("content") : captured["system"]
      assert_includes instructions, "zh-CN"
      assert_equal [ { "role" => "user", "content" => "Winter class" } ], captured.fetch("messages")
      assert_not_includes captured.to_json, key
      stub_request(:post, url).to_timeout
      assert_raises(DraftWriter::Failed) { DraftWriter.call(setting, language: "en", brief: "Facts") }
      assert_requested :post, url, times: 2
    end
  end
end
