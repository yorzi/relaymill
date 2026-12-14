require_relative "../config/environment"
require "rails/test_help"

class SegmentTest < ActiveSupport::TestCase
  setup do
    @workspace = Workspace.create!(name: "Example studio")
  end

  def leaf(field, operator, value = nil)
    { "field" => field, "operator" => operator, "value" => value }
  end

  def group(*rules, op: "AND")
    { "op" => op, "rules" => rules }
  end

  def contact(workspace, name, plan, locale: "en", subscribed: true)
    c = workspace.contacts.build(name: name, locale: locale, custom_attributes: { "plan" => plan }, tags: [ "reader" ])
    c.build_identity(channel_type: "email", address: "#{name.downcase}@example.test").subscribed = subscribed
    c.save!
    c
  end

  test "nested preview counts each matching contact once, returns the first ten, and recomputes saved rules" do
    matches = 12.times.map { |i| contact(@workspace, "Sample#{i}", i.even? ? "pro" : "team") }
    contact(@workspace, "Free", "free")
    contact(@workspace, "Inactive", "pro", subscribed: false)
    contact(@workspace, "Different", "team", locale: "zh-CN")
    contact(Workspace.create!(name: "Other"), "Hidden", "team")
    rules = group(leaf("contacts.locale", "eq", "en"), group(leaf("custom.plan", "eq", "pro"),
      leaf("custom.plan", "eq", "team"), op: "OR"), leaf("channel.email.active", "eq", true))
    segment = @workspace.segments.create!(name: "Readers", predicate: rules)
    preview = segment.reload.preview
    assert_equal 12, preview[:count]
    assert_equal matches.first(10).map(&:id), preview[:samples].pluck(:id)
    matches.first.update!(custom_attributes: { plan: "free" })
    assert_equal 11, segment.preview[:count]
  end

  test "operators bind literals, lists, JSON paths, booleans and date boundaries" do
    reader = contact(@workspace, "Reader", "pro")
    reader.update!(custom_attributes: { plan: "pro", score: 3, active: false })
    tests = [
      [ "contacts.name", "contains", "ead", true ], [ "contacts.name", "contains", "%", false ],
      [ "contacts.email_domain", "neq", "other.test", true ], [ "contacts.tags", "contains", "read", false ],
      [ "contacts.tags", "contains", "reader", true ], [ "contacts.tags", "exists", nil, true ],
      [ "custom.plan", "in", [ "pro", "team" ], true ], [ "custom.score", "not_in", [ 3 ], false ],
      [ "custom.score", "gte", 3, true ], [ "custom.score", "gt", 3, false ],
      [ "custom.score", "lt", 4, true ], [ "custom.score", "lte", 3, true ], [ "custom.active", "eq", false, true ],
      [ "custom.active", "eq", 0, false ], [ "custom.active", "in", [ 0 ], false ],
      [ "custom.active", "in", [ false ], true ], [ "custom.plan", "gt", 2, false ],
      [ "custom.missing", "not_exists", nil, true ], [ "channel.slack.active", "eq", false, true ],
      [ "contacts.created_at", "within_days", 1, true ], [ "contacts.created_at", "lt", "2000-01-01T00:00:00Z", false ]
    ]
    tests.each do |field, op, value, expected|
      relation = Segments::PredicateCompiler.new(group(leaf(field, op, value))).matches(@workspace)
      assert_equal expected, relation.exists?, "#{field} #{op} #{value.inspect}"
    end
  end

  test "invalid trees and values fail before issuing SQL" do
    rule = leaf("contacts.locale", "eq", "en")
    invalid = [ group(leaf("custom.invalid-key", "eq", "x")), group(leaf("contacts.locale", "arbitrary", "en")),
      group(group(group(group(rule)))), group(*Array.new(21, rule)), group, group(leaf("custom.n", "eq", 2**63)),
      group(leaf("custom.n", "in", [ -(2**63) - 1 ])), group(leaf("channel.unknown.active", "eq", true)) ]
    assert_no_queries do
      invalid.each do |tree|
        error = assert_raises(Segments::InvalidPredicateError) { Segments::PredicateCompiler.new(tree) }
        assert_match(/\Apredicate/, error.path)
      end
    end
  end
end

class SegmentAccessTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Studio")
    @other = Workspace.create!(name: "Other")
    password = SecureRandom.hex(16)
    user = User.create!(email_address: "editor@example.test", password: password)
    @member = @workspace.memberships.create!(user: user, role: "editor")
    get new_session_path
    token = css_select('meta[name="csrf-token"]').first["content"]
    post session_path, params: { email_address: user.email_address, password: password, authenticity_token: token }
    follow_redirect!
    @headers = { "X-CSRF-Token" => css_select('meta[name="csrf-token"]').first["content"] }
    @data = { segment: { name: "English readers", predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] } } }
  end

  test "authorized preview and save use the workspace in the session; demotion and removal apply immediately" do
    post preview_workspace_segments_path(@workspace), params: @data, headers: @headers, as: :json
    assert_response :success
    assert_equal({ "count" => 0, "samples" => [] }, response.parsed_body)
    assert_difference("Segment.count", 1) do
      post workspace_segments_path(@workspace), params: @data, headers: @headers, as: :json
    end
    assert_response :created
    segment = @workspace.segments.sole
    get workspace_segment_path(@other, segment)
    assert_response :not_found
    @member.update!(role: "viewer")
    get workspace_segment_path(@workspace, segment)
    assert_response :success
    assert_select "p", text: "No contacts match these conditions."
    post workspace_segments_path(@workspace), params: @data, headers: @headers, as: :json
    assert_response :forbidden
    @member.destroy!
    get workspace_segment_path(@workspace, segment)
    assert_response :not_found
  end

  test "Chinese preview reads the active workspace and only administrators see the native import shortcut" do
    @member.user.update!(locale: "zh-CN")
    @workspace.contacts.create!(name: "Reader", email: "reader@example.test")
    @other.contacts.create!(name: "Another reader", email: "reader@example.test")
    get workspace_segments_path(@workspace)
    assert_response :success
    assert_select 'main[lang="zh-CN"]'
    assert_select "h1", text: "联系人分群"
    assert_select 'a[href="/admin/contacts/imports/new"]', count: 0
    @member.update!(role: "admin")
    get workspace_segments_path(@workspace)
    assert_select 'a[href="/admin/contacts/imports/new"][target="_blank"][rel="noopener"]', count: 1
    post preview_workspace_segments_path(@workspace), params: @data, headers: @headers, as: :json
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal 1, response.parsed_body["count"]
    assert_equal [ "Reader" ], response.parsed_body["samples"].pluck("name")
    post workspace_segments_path(@workspace), params: @data, headers: @headers, as: :json
    assert_response :created
    @member.update!(role: "viewer")
    get workspace_segment_path(@workspace, @workspace.segments.sole)
    assert_select ".match-count", text: "1 人"
    assert_select 'a[href="/admin/contacts/imports/new"]', count: 0
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    get workspace_segments_path(@workspace)
    assert_select 'form[data-action="submit->segments#save"]', count: 0
  end

  test "invalid fields, comparisons and nesting have localized 422 responses before any contact read" do
    @member.user.update!(locale: "zh-CN")
    rule = @data.fetch(:segment).fetch(:predicate).fetch(:rules).first
    nested = rule
    4.times { nested = { op: "OR", rules: [ nested ] } }
    invalid = [
      [ { op: "AND", rules: [ rule.merge(field: "custom.1invalid") ] }, "键名" ],
      [ { op: "AND", rules: [ rule.merge(operator: "unknown") ] }, "比较方式" ],
      [ nested, "三层" ]
    ]
    sql = []
    capture = ->(event) { sql << event.payload[:sql] }
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      invalid.each do |tree, reason|
        [ preview_workspace_segments_path(@workspace), workspace_segments_path(@workspace) ].each do |route|
          post route, params: { segment: { predicate: tree, name: "Example" } }, headers: @headers, as: :json
          assert_response :unprocessable_content
          assert_includes response.parsed_body["error"], reason
          assert_match(/\Apredicate.rules/, response.parsed_body["path"])
        end
      end
    end
    refute sql.any? { |query| query.match?(/FROM "contacts"|INSERT INTO "segments"/i) }
  end

  test "invalid custom key is a structured 422 on preview and save, without a contacts query or write" do
    @data[:segment][:predicate][:rules].first[:field] = "custom.illegal'key"
    sql = []
    capture = ->(event) { sql << event.payload[:sql] }
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      [ preview_workspace_segments_path(@workspace), workspace_segments_path(@workspace) ].each do |route|
        post route, params: @data, headers: @headers, as: :json
        assert_response :unprocessable_content
        assert_equal "predicate.rules[0]", response.parsed_body["path"]
      end
    end
    refute sql.any? { |query| query.match?(/FROM "contacts"|INSERT INTO "segments"/i) }
  end
end
