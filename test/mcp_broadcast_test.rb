# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/test_log_audit"
require_relative "support/mcp_broadcast_fixture"

class McpBroadcastTest < ActiveSupport::TestCase
  setup do
    @pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    @restore = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    @workspace = Workspace.create!(name: "Gallery")
    @user = User.create!(email_address: "writer@example.test", password: SecureRandom.hex(16))
    @member = @workspace.memberships.create!(user: @user, role: "editor")
    @reviewer = User.create!(email_address: "review@example.test", password: SecureRandom.hex(16))
    @workspace.memberships.create!(user: @reviewer, role: "viewer", approver: true)
    @draft = McpBroadcastFixture.draft(@member)
    @fixture = McpBroadcastFixture.new
    @candidate = Rack::MockRequest.new(@fixture.endpoint)
    issue
    @args = { workspace_id: @workspace.id, broadcast_id: @draft.id }
  end

  teardown do
    ENV["RELAYMILL_PAUSE_DISPATCH"] = @pause
    ENV["RELAYMILL_RESTORE_REVIEW"] = @restore
  end

  test "the real endpoint stays unchanged and a writable token alone cannot schedule" do
    host = Rack::MockRequest.new(Rails.application)
    assert_equal %w[suggest_email_draft workspace_summary], result(rpc("tools/list", {}, host))["tools"].pluck("name").sort
    assert JSON.parse(rpc("tools/call", arguments(@args), host).body).key?("error")
    tool = result(rpc("tools/list"))["tools"].sole
    assert_equal "schedule_broadcast", tool["name"]
    assert_equal true, tool.dig("annotations", "destructiveHint")
    assert_equal false, tool.dig("annotations", "readOnlyHint")
    issue
    error "action_not_granted", rpc("tools/call", arguments(@args).merge(_meta: { broadcast_allowed: true }))
    error "action_not_granted", schedule(broadcast_id: @draft.id + 100)
    bare = McpEndpoint.new(MCP::Server.new(name: "test", tools: [ McpEndpoint::ScheduleBroadcast ]))
    error "action_not_granted", rpc("tools/call", arguments(@args), Rack::MockRequest.new(bare))
  end

  test "no segment requires exact confirmation before checking a particular decision" do
    allow_schedule
    approval = approve
    assert_no_activity do
      error "confirmation_required", schedule
      error "confirmation_required", schedule(approval_id: approval.id, confirm_all_contacts: false)
      [ 1, "true", nil ].each do |value|
        response = schedule(approval_id: approval.id, confirm_all_contacts: value)
        invalid = result(response)
        assert_equal true, invalid["isError"]
        assert_match(/Invalid arguments.*confirm_all_contacts/, invalid["content"].sole.fetch("text"))
      end
      error "approval_required", schedule(confirm_all_contacts: true)
      error "approval_required", schedule(confirm_all_contacts: true, approval_id: approval.id + 100)
    end
    assert_nil approval.reload.schedule_state
  end

  test "only an actual current decision for this exact broadcast qualifies" do
    allow_schedule
    @args[:confirm_all_contacts] = true
    approval = BroadcastApproval.submit!(@draft, @user)
    @args[:approval_id] = approval.id
    error "approval_required", schedule
    assert_equal :ok, approval.decide!(@reviewer, "rejected")
    error "approval_required", schedule
    active = approve
    error "approval_required", schedule
    assert_equal :ok, active.revoke!(@reviewer)
    error "approval_required", schedule(approval_id: active.id)
    stale = approve
    @draft.update!(subject: "Another edition")
    error "approval_required", schedule(approval_id: stale.id)
    forged = BroadcastApproval.submit!(@draft, @user)
    forged.update!(status: "approved")
    error "approval_required", schedule(approval_id: forged.id)
    assert_empty BroadcastApproval.where.not(schedule_state: nil)
    assert_empty Delivery.all
  end

  test "a valid request registers once through the web scheduler with no new recipients" do
    allow_schedule
    approval = approve
    add_reader
    @args.merge!(confirm_all_contacts: true, approval_id: approval.id)
    snapshot = approval.snapshot
    assert_no_activity do
      2.times do
        assert_equal({ "approval_id" => approval.id, "state" => "scheduled" }, payload(schedule))
      end
      assert_equal "scheduled", approval.reload.schedule_state
      assert_equal @user.id, approval.scheduled_by_id
      assert_equal snapshot, approval.snapshot
      assert_equal 1, approval.snapshot.size
      assert_nil Broadcasts::Schedule.new(approval).start_if_due!(2.hours.from_now)
      assert_equal :ok, approval.revoke!(@reviewer)
      error "approval_required", schedule
    end
  end

  test "a saved segment still needs a valid approval and matching membership" do
    allow_schedule
    @draft.update!(segment: @workspace.segments.create!(name: "Readers",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] }))
    error "approval_required", schedule
    approval = approve
    assert_equal "scheduled", payload(schedule(approval_id: approval.id))["state"]
    add_reader
    error "approval_required", schedule(approval_id: approval.id)
    assert_equal "superseded", approval.reload.status
    assert_empty Delivery.all
  end

  test "another draft cannot borrow the decision and missing timing cannot be supplied by the caller" do
    allow_schedule
    approval = approve
    @args.merge!(confirm_all_contacts: true, approval_id: approval.id)
    other = @draft.dup
    other.save!
    assert_no_activity do
      error "approval_required", schedule(broadcast_id: other.id)
      reply = result(schedule(scheduled_at: 1.hour.from_now.iso8601))
      assert_equal true, reply["isError"]
    end
    @draft.update!(scheduled_at: nil)
    untimed = approve
    error "time_required", schedule(approval_id: untimed.id)
    assert_nil untimed.reload.schedule_state
  end

  test "the original actor and time survive a repeat and a started schedule is never restarted" do
    allow_schedule
    approval = approve
    @args.merge!(confirm_all_contacts: true, approval_id: approval.id)
    assert_equal "scheduled", payload(schedule)["state"]
    first = approval.reload.updated_at
    travel 1.minute do
      assert_equal "scheduled", payload(schedule)["state"]
      assert_equal first, approval.reload.updated_at
      approval.update!(schedule_state: "sending")
      assert_no_activity { error "already_started", schedule }
      assert_equal "sending", approval.reload.schedule_state
    end
  end

  test "cross-workspace, read-only, expired, removed and restore access cannot register work" do
    allow_schedule
    approval = approve
    @args.merge!(confirm_all_contacts: true, approval_id: approval.id)
    other = Workspace.create!(name: "Other")
    other.memberships.create!(user: @user, role: "editor")
    assert_no_activity do
      error "unavailable", schedule(workspace_id: other.id)
      error "unavailable", schedule(broadcast_id: @draft.id + 100)
      ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
      error "unavailable", schedule
      ENV["RELAYMILL_RESTORE_REVIEW"] = @restore
      @member.update!(role: "viewer")
      assert_equal 403, schedule.status
      @member.update!(role: "editor")
      @token.revoke!
      assert_equal 401, schedule.status
      issue(writable: false)
      allow_schedule
      assert_equal 403, schedule.status
      issue
      allow_schedule
      travel 31.days do
        assert_equal 401, schedule.status
      end
      @member.destroy!
      assert_equal 401, schedule.status
    end
    assert_nil approval.reload.schedule_state
  end

  private

  def add_reader
    contact = @workspace.contacts.build(name: "Later reader", locale: "en")
    contact.build_identity(channel_type: "email", address: "later@example.test")
    contact.save!
  end

  def issue(writable: true)
    @raw = McpToken.issue!(@member, writable: writable)
    TestLogAudit.watch(:personal, @raw)
    @token = McpToken.authenticate(@raw)
  end

  def allow_schedule
    @fixture.allow(@token, :schedule)
  end

  def approve
    BroadcastApproval.submit!(@draft, @user).tap { |item| assert_equal :ok, item.decide!(@reviewer, "approved") }
  end

  def assert_no_activity(&block)
    assert_no_difference %w[Delivery.count DeliveryAttempt.count SolidQueue::Job.count BroadcastApproval.count], &block
  end

  def rpc(method, params = {}, client = @candidate)
    client.post("http://localhost/mcp", "HTTP_HOST" => "localhost", "HTTP_ACCEPT" => "application/json, text/event-stream",
      "CONTENT_TYPE" => "application/json", "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25", "HTTP_AUTHORIZATION" => "Bearer #{@raw}",
      input: JSON.generate(jsonrpc: "2.0", id: 1, method: method, params: params))
  end

  def arguments(args)
    { name: "schedule_broadcast", arguments: args }
  end

  def schedule(**args)
    rpc("tools/call", arguments(@args.merge(args)))
  end

  def result(response)
    assert_equal 200, response.status
    JSON.parse(response.body).fetch("result")
  end

  def payload(response, failed: false)
    body = result(response)
    assert_equal failed, !!body["isError"]
    body.fetch("structuredContent").tap { |value| assert_equal value, JSON.parse(body.fetch("content").sole.fetch("text")) }
  end

  def error(code, response)
    assert_equal({ "code" => code }, payload(response, failed: true))
  end
end
