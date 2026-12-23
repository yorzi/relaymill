require_relative "../config/environment"
require "rails/test_help"

class BroadcastIndexTest < ActionDispatch::IntegrationTest
  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "broadcasts-#{SecureRandom.hex(6)}"
    @workspace = Workspace.create!(name: "Studio")
    @actor = User.create!(email_address: "editor@example.test", password: SecureRandom.hex(16))
    @workspace.memberships.create!(user: @actor, role: "admin", approver: true)
    @viewer = User.create!(email_address: "viewer@example.test", password: SecureRandom.hex(16))
    @workspace.memberships.create!(user: @viewer, role: "viewer")
    @index = workspace_broadcasts_path(@workspace)
    get new_session_path
    post session_path, params: { email_address: @viewer.email_address, password: @viewer.password,
      authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    assert_redirected_to root_path
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
  end

  test "show the latest review, inactive schedules and a single name link per broadcast in both languages" do
    expected = { draft("<New>") => [ "Draft", "草稿" ] }
    { "pending" => [ "Pending review", "待审批" ], "approved" => [ "Approved", "已批准" ],
      "rejected" => [ "Rejected", "已拒绝" ], "revoked" => [ "Revoked", "已撤回" ],
      "superseded" => [ "Superseded", "已失效" ] }.each do |decision, labels|
      item = draft
      review(item, "superseded", "scheduled")
      review(item, decision)
      expected[item] = labels
    end
    expected[review(draft, "approved", "scheduled").broadcast] = [ "Scheduled", "已排期" ]
    expected[review(draft, "revoked", "scheduled").broadcast] = [ "Revoked · Schedule will not run", "已撤回 · 原排期不会执行" ]
    expected[review(draft, "superseded", "scheduled").broadcast] = [ "Superseded · Schedule will not run", "已失效 · 原排期不会执行" ]
    expected[review(draft, "approved", "sending", marketing: false).broadcast] = [ "Local preparation only", "仅在本地准备" ]
    Workspace.create!(name: "Foreign").broadcasts.create!(name: "Other issue", topic: "news", channel_type: "email")
    [ [ "en", "Email broadcasts" ], [ "zh-CN", "邮件广播" ] ].each_with_index do |(locale, title), position|
      @viewer.update!(locale:)
      get root_path
      assert_select "a[href=?]", @index, text: title
      get @index
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "h1", text: title
      assert_select "li a", count: expected.size
      assert_select "main form, main button", count: 0
      refute_match(/Other issue|private body|example\.test/, response.body)
      expected.each { |item, labels| assert_label(item, labels[position]) }
    end
  end

  test "a decision after dispatch does not erase submissions and an unknown outcome is never called complete" do
    rows = [
      [ "approved", %w[claiming], "Sending" ],
      [ "approved", %w[claiming unknown], "Sending · Awaiting confirmation" ],
      [ "approved", %w[failed provider_accepted], "Completed with failures" ],
      [ "approved", %w[suppressed suppressed], "Suppressed" ],
      [ "approved", %w[delivered bounced complained], "Submission complete" ],
      [ "revoked", %w[provider_accepted claiming], "Revoked · New submissions stopped" ],
      [ "revoked", %w[provider_accepted suppressed], "Revoked · Partially submitted" ],
      [ "revoked", %w[provider_accepted], "Revoked · Submission complete" ],
      [ "superseded", %w[claiming unknown], "Superseded · Awaiting confirmation" ]
    ].map do |decision, statuses, label|
      request = review(draft, decision, "sending", audience: readers.take(statuses.size))
      statuses.each_with_index { |status, index| result(request, index, status) }
      [ request.broadcast, label ]
    end
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      get @index
      rows.each { |item, label| assert_label(item, label) }
      previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
      begin
        ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
        get @index
        assert_label(rows[1].first, "Dispatch is paused · Awaiting confirmation")
      ensure
        ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
      end
    end
  end

  test "a prior suppression counts only while that reader is in the started snapshot" do
    kept, removed = 2.times.map do |index|
      item = draft
      previous = review(item, "revoked", "scheduled", audience: readers)
      result(previous, 0, "suppressed")
      current = review(item, "approved", "sending", audience: readers.drop(index))
      current.snapshot.each_index { |i| result(current, i, "provider_accepted") unless index.zero? && i.zero? }
      item
    end
    get @index
    assert_label(kept, "Partially submitted")
    assert_label(removed, "Submission complete")
  end

  test "an independent review rule blocks old schedules without erasing unknown or completed results" do
    scheduled = review(draft, "approved", "scheduled")
    scheduled.update!(decided_by: @actor, decided_at: 1.hour.ago)
    undecided = review(draft, "approved")
    incomplete = review(draft, "approved", "scheduled")
    incomplete.update!(decided_by: @viewer)
    valid = review(draft, "approved", "scheduled")
    valid.update!(decided_by: @viewer, decided_at: 1.hour.ago)
    held = review(draft, "approved", "sending", audience: readers)
    %w[provider_accepted claiming unknown].each_with_index { |status, i| result(held, i, status) }
    finished = review(draft, "approved", "sending", audience: readers.take(1))
    result(finished, 0, "delivered")

    get @index
    assert_label(scheduled.broadcast, "Scheduled")
    calls = []
    rules = RelayMill::ExtensionRegistry.new
    rule = Object.new
    target = @workspace.id
    rule.define_singleton_method(:separate_reviewer?) { |id| calls << id; id == target }
    rules.register(:review, rule)
    original = scheduled.attributes
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
        get @index
        assert_label(scheduled.broadcast, "Independent approval missing · Schedule will not run")
        assert_label(incomplete.broadcast, "Independent approval missing · Schedule will not run")
        assert_label(undecided.broadcast, "Independent approval missing")
        assert_label(valid.broadcast, "Scheduled")
        assert_label(held.broadcast, "Independent approval missing · Awaiting confirmation")
        assert_label(finished.broadcast, "Independent approval missing · Submission complete")
        assert_equal [ target ], calls
        @viewer.update!(locale: "zh-CN")
        get @index
        assert_label(scheduled.broadcast, "缺少独立审批 · 原排期不会执行")
        assert_label(held.broadcast, "缺少独立审批 · 等待确认")
        assert_label(finished.broadcast, "缺少独立审批 · 提交完成")
        get workspace_broadcast_path(@workspace, scheduled.broadcast)
        assert_select "#broadcast-status", text: /缺少独立审批 · 原排期不会执行/
        assert_select "#broadcast-status a[href=?]", workspace_broadcast_approval_path(@workspace, scheduled.broadcast, scheduled)
        assert_select "#broadcast-status", text: /已排期/, count: 0
        assert_select "main form", count: 0
        get workspace_broadcast_path(@workspace, valid.broadcast)
        assert_select "#broadcast-status", text: /已排期/
        assert_select "#broadcast-status a", count: 0
      end
    end
    assert_equal original, scheduled.reload.attributes
  end

  test "a rule lookup failure holds fifty old approvals with one rule lookup and one state query" do
    50.times { review(draft, "approved", "scheduled") }
    reads = 0
    count = lambda do |*args|
      event = args.last
      reads += 1 if event[:name] != "SCHEMA" && event[:sql].match?(/\bFROM "(broadcasts|broadcast_approvals|deliveries)"/i)
    end
    calls = 0
    rules = RelayMill::ExtensionRegistry.new
    rule = Object.new
    rule.define_singleton_method(:separate_reviewer?) do |_id|
      calls += 1
      raise "unavailable"
    end
    rules.register(:review, rule)
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      ActiveSupport::Notifications.subscribed(count, "sql.active_record") { get @index }
      assert_equal 2, reads
      assert_equal 1, calls
      assert_select "li span", text: "Independent approval missing · Schedule will not run", count: 50
    end
  end

  test "the first fifty rows need one page read and one state query" do
    oldest = review(draft, "rejected").broadcast
    50.times { review(draft, "pending") }
    reads = 0
    count = lambda do |*args|
      event = args.last
      reads += 1 if event[:name] != "SCHEMA" && event[:sql].match?(/\bFROM "(broadcasts|broadcast_approvals|deliveries)"/i)
    end
    ActiveSupport::Notifications.subscribed(count, "sql.active_record") { get @index }
    assert_equal 2, reads
    assert_select "li span", text: "Pending review", count: 50
    get css_select("main > a").last["href"]
    assert_select "li", count: 1
    assert_label(oldest, "Rejected")
  end

  private

  def assert_label(item, label)
    link = css_select("li a[href='#{workspace_broadcast_path(@workspace, item)}']").sole
    assert_equal item.name, link.text
    assert_equal label, link.ancestors("li").first.at_css("span").text
  end

  def draft(name = "Same name")
    @workspace.broadcasts.create!(name:, topic: "news", channel_type: "email")
  end

  def readers
    @readers ||= 3.times.map do |index|
      identity = @workspace.contacts.create!(email: "reader-#{index}@example.test").channel_identities.sole
      [ identity.contact_id.to_s, identity.id.to_s, "1" ]
    end
  end

  def review(broadcast, status, schedule = nil, audience: [], marketing: true)
    intent = { "body_markdown" => "private body" }
    intent["marketing"] = {} if marketing
    broadcast.broadcast_approvals.create!(status:, submitted_by: @actor, snapshot: audience, intent:,
      intent_digest: Broadcasts::Intent.digest(intent), sender: {}, schedule_state: schedule, scheduled_by_id: schedule && @actor.id)
  end

  def result(request, index, status)
    @account ||= @workspace.configure_ses!(region: "eu-west-1", from_address: "sender@example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    contact, identity, version = request.snapshot.fetch(index)
    request.broadcast.deliveries.create!(workspace_id: @workspace.id, broadcast_approval: request, channel_type: "email",
      channel_account_id: @account.id, contact_id: contact, channel_identity_id: identity, address_version: version,
      marketing: true, status:, suppression_reason: ("unsubscribed" if status == "suppressed"))
  end
end
