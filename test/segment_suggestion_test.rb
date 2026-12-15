require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/model_dns"

class SegmentSuggestionTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false
  include WebMock::API

  OPENAI = "https://api.openai.com/v1/chat/completions"
  ANTHROPIC = "https://api.anthropic.com/v1/messages"
  BRIEF = 'English readers who subscribed to email and custom.internal_plan is "orchid" or "Private value"'
  ZH = "选出中文读者，已订阅邮件，custom.internal_plan 为“orchid”或“Private value”"
  TREE = { op: "AND", rules: [
    { field: "contacts.locale", operator: "eq", value: "v0" },
    { field: "channel.email.active", operator: "eq", value: "v1" },
    { field: "field2", operator: "in", value: %w[v2 v3] }
  ] }.freeze

  setup do
    @cache_prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "suggestion-#{SecureRandom.hex(6)}"
    @pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    @workspace = Workspace.create!(name: "Private studio")
    password = SecureRandom.hex(16)
    @user = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: password)
    @member = @workspace.memberships.create!(user: @user, role: "editor")
    @path = suggest_workspace_segments_path(@workspace)
    @key = SecureRandom.hex(20)
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: password, authenticity_token: csrf }
    assert_response :redirect
  end

  teardown do
    ENV["RELAYMILL_PAUSE_DISPATCH"] = @pause
    Rack::Attack.cache.prefix = @cache_prefix
    @workspace.destroy!
    @other&.destroy!
    @user.destroy!
  end

  test "both presets receive only fixed terms and references and return scoped local counts without writes" do
    @other = Workspace.create!(name: "Hidden")
    [ [ "openai", OPENAI, "en", BRIEF ], [ "anthropic", ANTHROPIC, "zh-CN", ZH ] ].each do |provider, url, locale, brief|
      @user.update!(locale: locale)
      configure(provider)
      [ @workspace, @other ].each do |workspace|
        contact = workspace.contacts.build(name: "Sensitive", locale: locale, custom_attributes: { internal_plan: "orchid" })
        contact.build_identity(channel_type: "email", address: "local-#{locale}@example.test").subscribed = true
        contact.save!
      end
      load_form
      assert_includes response.body, LlmSetting::PROVIDERS.fetch(provider)
      assert_not_includes response.body, @key
      captured = nil
      request = stub_request(:post, url).to_return do |call|
        captured = JSON.parse(call.body)
        answer(TREE.to_json, provider)
      end
      assert_no_difference [ "Segment.count", "Delivery.count", "DraftProposal.count", "Contact.count", "BroadcastApproval.count" ] do
        suggest(brief)
        assert_response :success
      end
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_equal %w[count predicate], response.parsed_body.keys.sort
      assert_equal 1, response.parsed_body["count"]
      rules = response.parsed_body.dig("predicate", "rules")
      assert_equal [ locale, true, [ "orchid", "Private value" ] ], rules.pluck("value")
      assert_equal "custom.internal_plan", rules.last["field"]
      refute_match(/Sensitive|@example|#{@key}/, response.body)
      refute_match(/Sensitive|Private|orchid|internal_plan|@example|#{@key}|选出|readers/, captured.to_json)
      payload = JSON.parse(captured.fetch("messages").last.fetch("content"))
      conjunction = locale == "en" ? [ "v1", "channel.email.active", "AND" ] : [ ",", "v1", "channel.email.active", "," ]
      assert_equal({ "fields" => %w[contacts.locale channel.email.active field2],
        "terms" => [ "contacts.locale", "v0", *conjunction, "field2", "eq", "v2", "OR", "v3" ],
        "values" => { "v0" => "text", "v1" => "boolean", "v2" => "text", "v3" => "text" } }, payload)
      assert_requested request, times: 1
    end
  end

  test "no preset, viewer, wrong workspace, stale revision or paused recovery cannot request suggestions" do
    get workspace_segments_path(@workspace)
    assert_select "textarea", count: 0
    assert_includes response.body, I18n.t("segment_ai.no_preset")
    @member.update!(role: "admin")
    get workspace_segments_path(@workspace)
    assert_select "a[href=?]", workspace_model_settings_path(@workspace)
    configure
    load_form
    suggest(path: suggest_workspace_segments_path(@workspace.id + 1))
    assert_response :not_found
    configure("anthropic")
    suggest
    assert_response :conflict
    load_form
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    suggest
    assert_response :conflict
    get workspace_segments_path(@workspace)
    assert_includes response.body, I18n.t("segment_ai.paused")
    assert_select "textarea", count: 0
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    @member.update!(role: "viewer")
    suggest
    assert_response :forbidden
    get workspace_segments_path(@workspace)
    assert_select ".segment-assistant", count: 0
    assert_not_requested :post, OPENAI
    assert_not_requested :post, ANTHROPIC
  end

  test "invalid instructions and extra inputs are rejected before any provider call" do
    configure
    load_form
    [ "", "custom._key", "🧁", "custom.n > 9007199254740992", "email " * 102, "x" * 1001, [ BRIEF ], nil ].each do |text|
      suggest(text)
      assert_response :unprocessable_content
    end
    suggest(extra: { samples: [ "Sensitive" ] })
    assert_response :unprocessable_content
    assert_not_requested :post, OPENAI
  end

  test "discard changed preset, lost permissions and a recovery pause during inference" do
    configure
    [ -> { configure("anthropic") }, -> { ENV["RELAYMILL_PAUSE_DISPATCH"] = "1" }, -> { @member.update!(role: "viewer") } ].each do |change|
      configure
      load_form
      stub_request(:post, OPENAI).to_return do
        change.call
        answer(TREE.to_json)
      end
      without_contact_query { suggest }
      assert_response :conflict
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    end
    assert_requested :post, OPENAI, times: 3
  end

  test "missing references, invalid operators, invented fields and malformed model responses fail before counting" do
    configure
    load_form
    valid = TREE.to_json
    [ valid.sub("field2", "custom.internal_plan"), valid.sub("v2", "orchid"), valid.sub("v0", "v1"),
      valid.sub("eq", "unknown"), valid.sub("contacts.locale", "contacts.name"), valid.sub('"op":', '"op":"OR","op":'),
      valid.sub('"v2","v3"', '"v2"'), "{}", "[]", "private response", "x" * 16_385 ].each do |output|
      stub_request(:post, OPENAI).to_return(answer(output))
      without_contact_query { suggest }
      assert_response :unprocessable_content
      assert_not_includes response.body, "private response"
    end
    assert_empty @workspace.segments
  end

  test "failure is localized, retry is explicit and the manual preview still works" do
    @user.update!(locale: "zh-CN")
    configure
    load_form
    request = stub_request(:post, OPENAI).to_timeout.then.to_return(answer(TREE.to_json))
    suggest
    assert_response :bad_gateway
    assert_includes response.body, "请重试"
    assert_requested request, times: 1
    post preview_workspace_segments_path(@workspace), as: :json, headers: @headers,
      params: { segment: { predicate: { op: "AND", rules: [ { field: "contacts.name", operator: "exists" } ] } } }
    assert_response :success
    assert_equal 0, response.parsed_body["count"]
    suggest
    assert_response :success
    assert_requested request, times: 2
  end

  test "typed local values, presence, dates and nested groups survive restoration" do
    instruction = Segments::Instruction.new('custom.id is "001" and custom.enabled is false and (custom.rate > -3.5 or joined within 7 days) and tags exists')
    rules = [
      { field: "field0", operator: "eq", value: "v0" }, { field: "field1", operator: "eq", value: "v1" },
      { op: "OR", rules: [ { field: "field2", operator: "gt", value: "v2" }, { field: "contacts.created_at", operator: "within_days", value: "v3" } ] },
      { field: "contacts.tags", operator: "exists" }
    ]
    restored = instruction.resolve({ op: "AND", rules: rules }.to_json).fetch("rules")
    assert_equal [ "001", false, -3.5, 7 ], [ *restored.first(2).pluck("value"), *restored.third.fetch("rules").pluck("value") ]
    assert_equal "contacts.tags", restored.last.fetch("field")
    refute restored.last.key?("value")
  end

  private

  def csrf
    css_select("meta[name=csrf-token]").sole["content"]
  end

  def load_form
    get workspace_segments_path(@workspace)
    assert_response :success
    @headers = { "X-CSRF-Token" => csrf }
    @revision = css_select("textarea[data-revision]").sole["data-revision"]
  end

  def configure(provider = "openai")
    @workspace.configure_model!(provider: provider, model: "fixture", api_key: @key)
    @workspace.select_model!(provider)
  end

  def suggest(brief = BRIEF, path: @path, extra: {})
    post path, as: :json, headers: @headers, params: { suggestion: { brief: brief, revision: @revision }.merge(extra) }
  end

  def answer(text, provider = "openai")
    body = provider == "openai" ? { choices: [ { message: { content: text } } ] } : { content: [ { type: "text", text: text } ] }
    { status: 200, body: JSON.generate(body), headers: { "Content-Type" => "application/json" } }
  end

  def without_contact_query(&block)
    queries = []
    listener = ->(event) { queries << event.payload[:sql] if event.payload[:sql].include?('FROM "contacts"') }
    ActiveSupport::Notifications.subscribed(listener, "sql.active_record", &block)
    assert_empty queries
  end
end
