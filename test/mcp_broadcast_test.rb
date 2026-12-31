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
    # Also exercise the handler checks independently of the SDK visibility filter.
    tools = [ McpEndpoint::PreviewBroadcastApproval, McpEndpoint::RequestBroadcastApproval, McpEndpoint::ScheduleBroadcast ]
    @unfiltered = Rack::MockRequest.new(McpEndpoint.new(MCP::Server.new(name: "test", tools: tools)))
    issue
    @args = { workspace_id: @workspace.id, broadcast_id: @draft.id }
  end

  teardown do
    ENV["RELAYMILL_PAUSE_DISPATCH"] = @pause
    ENV["RELAYMILL_RESTORE_REVIEW"] = @restore
    if self.class.uses_transaction?(name) && @workspace&.persisted?
      BroadcastApproval.where(broadcast_id: @workspace.broadcasts.select(:id)).delete_all
      @workspace.reload.destroy!
      @reviewer&.destroy!
      @user&.destroy!
    end
  end

  test "discovery distinguishes a read-only preview from a request for human review" do
    tools = result(rpc("tools/list")).fetch("tools").index_by { |tool| tool.fetch("name") }
    preview = tools.fetch("preview_broadcast_approval")
    assert_match(/Count the current eligible list.*No contact details or message content/, preview.fetch("description"))
    assert_equal true, preview.dig("annotations", "readOnlyHint")
    assert_equal false, preview.dig("annotations", "destructiveHint")
    ids = %w[broadcast_id workspace_id]
    assert_equal ids, preview.dig("inputSchema", "properties").keys.sort
    assert_equal ids, preview.dig("inputSchema", "required").sort

    request = tools.fetch("request_broadcast_approval")
    assert_match(/for human approval.*never approves or schedules it/, request.fetch("description"))
    assert_equal false, request.dig("annotations", "readOnlyHint")
    assert_equal true, request.dig("annotations", "destructiveHint")
    schema = request.fetch("inputSchema")
    assert_equal (ids + [ "review_digest" ]).sort, schema.fetch("required").sort
    assert_equal "^[0-9a-f]{64}$", schema.dig("properties", "review_digest", "pattern")
    assert_equal "boolean", schema.dig("properties", "confirm_all_contacts", "type")
  end

  test "the default tool pair stays unchanged and a writable token alone cannot schedule" do
    host = Rack::MockRequest.new(Rails.application)
    assert_equal %w[suggest_email_draft workspace_summary], result(rpc("tools/list", {}, host))["tools"].pluck("name").sort
    assert JSON.parse(rpc("tools/call", arguments(@args), host).body).key?("error")
    tools = result(rpc("tools/list"))["tools"].index_by { |entry| entry["name"] }
    assert_equal %w[preview_broadcast_approval request_broadcast_approval schedule_broadcast], tools.keys.sort
    tool = tools.fetch("schedule_broadcast")
    assert_match(/approval_id.*human-approved/, tool.fetch("description"))
    assert_match(/If the time has arrived, a person must confirm in the web app/, tool.fetch("description"))
    schema = tool.fetch("inputSchema")
    assert_equal false, schema.fetch("additionalProperties")
    # Leave missing-ID refusals to the handler, after the audience confirmation check.
    assert_equal %w[broadcast_id workspace_id], schema.fetch("required").sort
    fields = schema.fetch("properties")
    approval = fields.fetch("approval_id")
    assert_equal({ "type" => "integer", "minimum" => 1 }, approval.slice("type", "minimum"))
    assert_match(/Required to schedule/, approval.fetch("description"))
    assert_equal "boolean", fields.dig("confirm_all_contacts", "type")
    assert_match(/Without a segment.*true/, fields.dig("confirm_all_contacts", "description"))
    assert_equal true, tool.dig("annotations", "destructiveHint")
    assert_equal false, tool.dig("annotations", "readOnlyHint")
    issue
    error "action_not_granted", rpc("tools/call", arguments(@args).merge(_meta: { broadcast_allowed: true }))
    error "action_not_granted", schedule(broadcast_id: @draft.id + 100)
    bare = McpEndpoint.new(MCP::Server.new(name: "test", tools: [ McpEndpoint::ScheduleBroadcast ]))
    error "action_not_granted", rpc("tools/call", arguments(@args), Rack::MockRequest.new(bare))
  end

  test "the host lists and resolves only opted-in operations on each request" do
    host = Rack::MockRequest.new(Rails.application)
    original = @raw
    base = %w[suggest_email_draft workspace_summary]
    list = -> { result(rpc("tools/list", {}, host))["tools"].pluck("name").sort }
    [ true, false ].repeated_permutation(2) do |submit, schedule|
      issue(submit: submit, schedule: schedule)
      expected = base.dup
      expected += %w[preview_broadcast_approval request_broadcast_approval] if submit
      expected << "schedule_broadcast" if schedule
      assert_equal expected.sort, list.call
      reply = rpc("tools/call", arguments(@args), host)
      if schedule
        error "confirmation_required", reply
      else
        assert JSON.parse(reply.body).key?("error")
      end
    end
    issue(submit: true, schedule: true)
    @member.update!(role: "viewer")
    assert_equal base, list.call
    @member.update!(role: "editor")
    assert_equal 5, list.call.size
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    assert_equal base, list.call
    ENV["RELAYMILL_RESTORE_REVIEW"] = @restore
    @raw = original
    assert_equal base, list.call
    assert_empty BroadcastApproval.all
  end

  test "submission requires its own grant, a new preview and explicit confirmation without a segment" do
    allow_schedule
    error "action_not_granted", preview
    error "action_not_granted", request_review("a" * 64)
    issue(submit: true)
    current = payload(preview)
    assert_equal %w[count requires_confirmation review_digest], current.keys.sort
    assert_equal current, payload(preview)
    assert_equal true, current["requires_confirmation"]
    assert_equal 1, current["count"]
    version = current.fetch("review_digest")
    assert_match(/\A[0-9a-f]{64}\z/, version)
    TestLogAudit.watch(:schedule_review, version)
    error "confirmation_required", request_review(version)
    error "confirmation_required", request_review(version, confirm_all_contacts: false)
    assert_empty BroadcastApproval.all
    submitted = payload(request_review(version, confirm_all_contacts: true))
    request = BroadcastApproval.sole
    assert_equal({ "approval_id" => request.id, "state" => "pending" }, submitted)
    assert_equal @user, request.submitted_by
    assert_nil request.decided_by
    assert_nil request.schedule_state
    assert_no_activity do
      error "review_active", request_review(version, confirm_all_contacts: true)
      error "review_active", preview
      error "action_not_granted", schedule(approval_id: request.id, confirm_all_contacts: true)
      assert_equal :ok, request.decide!(@reviewer, "rejected")
      error "review_changed", request_review(version, confirm_all_contacts: true)
      refute_equal version, payload(preview)["review_digest"]
    end
  end

  test "approval preview rejects a studio letter with only a link definition without exposing the draft" do
    issue(submit: true)
    @draft.update!(email_format: "studio_letter", subject: "Private headline",
      body_markdown: "[draft]: https://example.test/private-story")
    assert_no_activity do
      response = preview
      error "review_unavailable", response
      refute_match(/Private headline|private-story|Alder|alder@example\.test|review_digest/, response.body)
    end
  end

  %i[preview submit].product(%i[revocation edit competing_review]).each do |operation, change|
    example = test "MCP #{operation} checks #{change} after rendering a personalized letter outside the write transaction" do
      @draft.update!(email_format: "studio_letter", subject: "Private headline", body_markdown: "## For {{ contact.name }}")
      issue(submit: true)
      if operation == :submit
        version = payload(preview).fetch("review_digest")
        TestLogAudit.watch(:schedule_review, version)
      end

      winner = nil
      response = while_rendering(operation, version) do
        case change
        when :revocation
          @token.revoke!
        when :edit
          @draft.update!(subject: "Replacement headline")
        when :competing_review
          winner = BroadcastApproval.submit!(@draft, @user)
        end
      end

      case change
      when :revocation
        error "unavailable", response
      when :edit
        error(operation == :preview ? "review_unavailable" : "review_changed", response)
      when :competing_review
        error "review_active", response
      end
      refute_match(/Private headline|Replacement headline|Alder|alder@example\.test|review_digest|approval_id|requires_confirmation|"count"/, response.body)
      refute_includes response.body, version if version
      expected = winner ? [ [ winner.id, "pending", nil, nil ] ] : []
      assert_equal expected, @draft.broadcast_approvals.reload.pluck(:id, :status, :decided_by_id, :schedule_state)
      assert_empty Delivery.where(workspace_id: @workspace.id)
      assert_empty SolidQueue::Job.all
    end
    # Only these cases need committed setup and two real database connections.
    uses_transaction example
  end

  test "the digest binds sender, content, identity, actor grant and decision history" do
    issue(submit: true)
    version = payload(preview).fetch("review_digest")
    issue(submit: true)
    assert_no_activity do
      error "review_changed", request_review(version, confirm_all_contacts: true)
      version = payload(preview).fetch("review_digest")
      @draft.update!(subject: "New copy")
      error "review_changed", request_review(version, confirm_all_contacts: true)
      version = payload(preview).fetch("review_digest")
      @draft.channel_account.update!(from_address: "another@example.test")
      error "review_changed", request_review(version, confirm_all_contacts: true)
      version = payload(preview).fetch("review_digest")
      @workspace.contacts.sole.channel_identities.sole.update!(subscribed: false)
      error "review_unavailable", request_review(version, confirm_all_contacts: true)
      error "review_unavailable", preview
    end
  end

  test "an invalid personalized subject exposes no web contact hint through either MCP operation" do
    issue(submit: true)
    @draft.update!(subject: "Hi {{ contact.name }}")
    version = payload(preview).fetch("review_digest")
    @workspace.contacts.sole.update!(name: "Private\tReader")
    assert_no_activity do
      [ preview, request_review(version, confirm_all_contacts: true) ].each do |response|
        error "review_unavailable", response
        refute_match(/Private|alder@example|contact_id|\/contacts\/|control characters/i, response.body)
      end
    end
  end

  test "a re-evaluated segment with one different contact invalidates the same count" do
    issue(submit: true)
    @draft.update!(segment: @workspace.segments.create!(name: "English",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] }))
    previous = payload(preview)
    assert_equal false, previous["requires_confirmation"]
    @workspace.contacts.sole.update!(locale: "zh-CN")
    add_reader
    identity = @workspace.contacts.find_by!(name: "Later reader").channel_identities.sole
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(topic: "notes", address_version: 1, granted_at: 1.day.ago,
      source: "Synthetic signup", recorded_by: @user)
    error "review_changed", request_review(previous["review_digest"])
    assert_empty BroadcastApproval.all
    current = payload(preview)
    assert_equal previous["count"], current["count"]
    refute_equal previous["review_digest"], current["review_digest"]
    assert_equal "pending", payload(request_review(current["review_digest"]))["state"]
    assert_equal identity.id.to_s, BroadcastApproval.sole.snapshot.sole.second
  end

  test "reviewing cannot select an empty audience or reach another workspace or a restore copy" do
    issue(submit: true)
    other = Workspace.create!(name: "Another")
    empty = @draft.dup
    empty.save!
    assert_no_activity do
      error "review_unavailable", preview(broadcast_id: empty.id)
      error "review_unavailable", request_review("a" * 64, broadcast_id: empty.id, confirm_all_contacts: true)
      error "unavailable", preview(workspace_id: other.id)
      version = payload(preview).fetch("review_digest")
      ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
      error "unavailable", preview
      error "unavailable", request_review(version, confirm_all_contacts: true)
      ENV["RELAYMILL_RESTORE_REVIEW"] = @restore
      issue(writable: false)
      assert_equal 403, request_review(version, confirm_all_contacts: true).status
      error "action_not_granted", preview
    end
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

  test "a due broadcast needs a person even with a fresh grant and explicit full-list confirmation" do
    allow_schedule
    @draft.update!(scheduled_at: 1.minute.ago)
    approval = approve
    @workspace.contacts.sole.channel_identities.sole.update!(subscribed: false)
    assert_no_activity do
      error "confirmation_required", schedule(approval_id: approval.id)
      error "human_review_required", schedule(approval_id: approval.id, confirm_all_contacts: true)
      assert_equal "approved", approval.reload.status
      assert_nil approval.schedule_state
      assert_nil approval.scheduled_by_id
    end
  end

  test "a segment that reaches its approved time also needs web confirmation" do
    allow_schedule
    @draft.update!(scheduled_at: 1.minute.from_now.change(usec: 0), segment: @workspace.segments.create!(name: "Readers",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] }))
    approval = approve
    travel_to @draft.scheduled_at do
      assert_no_activity { error "human_review_required", schedule(approval_id: approval.id) }
      assert_nil approval.reload.schedule_state
    end
  end

  test "the original actor and time survive a repeat and a started schedule is never restarted" do
    allow_schedule
    approval = approve
    @args.merge!(confirm_all_contacts: true, approval_id: approval.id)
    scheduled_at = @draft.reload.scheduled_at
    assert_equal "scheduled", payload(schedule)["state"]
    first = approval.reload.updated_at
    assert_equal @user.id, approval.scheduled_by_id

    editor = @workspace.memberships.find_by!(user: @reviewer)
    editor.update!(role: "editor")
    issue(member: editor, schedule: true)
    assert_equal @reviewer.id, @token.user_id
    travel_to scheduled_at + 1.second do
      assert_no_activity do
        assert_equal({ "approval_id" => approval.id, "state" => "scheduled" }, payload(schedule))
      end
      assert_equal first, approval.reload.updated_at
      assert_equal "scheduled", approval.schedule_state
      assert_equal @user.id, approval.scheduled_by_id
      assert_equal scheduled_at, @draft.reload.scheduled_at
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
      assert_equal 403, schedule.status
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

  # Pause the actual SDK request on return from the real letter renderer.
  # The other connection must commit its change before the request resumes.
  def while_rendering(operation, version)
    ready = Queue.new
    resume = Queue.new
    observations = []
    renderer = Broadcasts::EmailMessage::Template
    request = Thread.new do
      ApplicationRecord.connection_pool.with_connection do |db|
        probe = TracePoint.new(:call, :return) do |frame|
          next unless frame.method_id == :render && frame.defined_class == renderer

          observations << [ frame.event, db.transaction_open? ]
          next unless frame.event == :return && observations.size == 2

          message = frame.return_value
          ready << [ db.object_id, message.text.include?("Alder") && message.html.include?("Alder") ]
          resume.pop
        end
        ApplicationRecord.cache do
          probe.enable(target_thread: Thread.current) do
            operation == :preview ? preview : request_review(version, confirm_all_contacts: true)
          end
        end
      end
    ensure
      ready.close
    end

    begin
      connection, personalized = ready.pop(timeout: 20)
      assert personalized, "The real personalized letter was not rendered"
      assert_equal [ [ :call, false ], [ :return, false ] ], observations
      ApplicationRecord.connection_pool.with_connection do |writer|
        refute_equal connection, writer.object_id
        yield
        refute writer.transaction_open?
      end
    ensure
      resume.close
      request.join
    end
    assert_equal [ [ :call, false ], [ :return, false ] ], observations
    request.value
  end

  def add_reader
    contact = @workspace.contacts.build(name: "Later reader", locale: "en")
    contact.build_identity(channel_type: "email", address: "later@example.test")
    contact.save!
  end

  def issue(member: @member, writable: true, submit: false, schedule: false)
    @raw = McpToken.issue!(member, writable: writable, broadcast_submission: submit, broadcast_scheduling: schedule)
    TestLogAudit.watch(:personal, @raw)
    @token = McpToken.authenticate(@raw)
  end

  def allow_schedule
    issue(schedule: true)
  end

  def approve
    BroadcastApproval.submit!(@draft, @user).tap { |item| assert_equal :ok, item.decide!(@reviewer, "approved") }
  end

  def assert_no_activity(&block)
    assert_no_difference %w[Delivery.count DeliveryAttempt.count SolidQueue::Job.count BroadcastApproval.count], &block
  end

  def rpc(method, params = {}, client = @unfiltered)
    client.post("http://localhost/mcp", "HTTP_HOST" => "localhost", "HTTP_ACCEPT" => "application/json, text/event-stream",
      "CONTENT_TYPE" => "application/json", "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25", "HTTP_AUTHORIZATION" => "Bearer #{@raw}",
      input: JSON.generate(jsonrpc: "2.0", id: 1, method: method, params: params))
  end

  def arguments(args)
    { name: "schedule_broadcast", arguments: args }
  end

  def preview(**args)
    rpc("tools/call", name: "preview_broadcast_approval", arguments: @args.merge(args))
  end

  def request_review(version, **args)
    rpc("tools/call", name: "request_broadcast_approval", arguments: @args.merge(review_digest: version, **args))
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
