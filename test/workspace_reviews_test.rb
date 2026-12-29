require_relative "../config/environment"
require "rails/test_help"
require_relative "support/sequence_fixture"
require_relative "support/held_broadcasts"

class WorkspaceReviewsTest < ActionDispatch::IntegrationTest
  include SequenceFixture

  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "reviews-#{SecureRandom.hex(8)}"
    @marketing = Rails.application.config.x.ses_marketing
    @user = User.create!(email_address: "author@example.test", password: SecureRandom.hex(16))
    @workspace = Workspace.create!(name: "Review studio")
    @other = Workspace.create!(name: "Other studio")
    @member = @workspace.memberships.create!(user: @user, role: "admin")
    @index = workspace_reviews_path(@workspace)
    get @index
    assert_redirected_to new_session_path
    follow_redirect!
    post session_path, params: { email_address: @user.email_address, password: @user.password,
      authenticity_token: css_select('meta[name="csrf-token"]').first["content"] }
    assert_redirected_to @index
  end

  teardown do
    Rails.application.config.x.ses_marketing = @marketing
    Rack::Attack.cache.prefix = @prefix
  end

  test "an active member sees metadata for this workspace only without making decisions" do
    request = submit_request
    submit_request(@other, name: "Hidden broadcast")
    @other.memberships.create!(user: @user, role: "admin", approver: true)
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "BroadcastApproval.count" ] do
      get @index
      assert_response :success
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_select "a[href=?]", workspace_broadcast_approval_path(@workspace, request.broadcast_id, request)
      assert_select "main form, main button", count: 0
      assert_select ".guide-warning", text: /No reviewer is assigned/
      assert_select ".review-kinds a[aria-current=page]", text: /1 pending/
      assert_no_match(/Hidden broadcast|example\.test|private body|private-sender|private-target/i, response.body)
      get workspace_reviews_path(@other)
      assert_response :success
      assert_select "form[action=?]", workspace_switch_path
      refute_includes response.body, "Hidden broadcast"
      @member.destroy!
      get @index
      assert_response :not_found
    end
    assert_equal "pending", request.reload.status
  end

  test "only the submitter sees the pending handoff on their own broadcast in a separate review workspace" do
    @member.update!(approver: true)
    @other.memberships.create!(user: @user, role: "admin", approver: true)
    author = User.create!(email_address: "editor@example.test", password: SecureRandom.hex(16))
    @workspace.memberships.create!(user: author, role: "editor")
    mine = submit_request
    submit_request(name: "Another submission", author:)
    submit_request(@other)
    calls = []
    rules = RelayMill::ExtensionRegistry.new
    rule = Object.new
    target = @workspace.id
    rule.define_singleton_method(:separate_reviewer?) { |id| calls << id; id == target }
    rules.register(:review, rule)

    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      get @index
      assert_equal [ target ], calls
      assert_select "main > p", text: /reviewer other than the submitter/
      assert_select "li a[aria-describedby]", count: 1
      assert_select "li a[href=?][aria-describedby=?]",
        workspace_broadcast_approval_path(@workspace, mine.broadcast_id, mine), "reviewer-#{mine.id}"
      assert_select ".review-state strong", text: /You submitted this version/, count: 1
      assert_select "main button, main form", count: 0
      refute_match(/example\.test|private-target|private body/, response.body)

      @user.update!(locale: "zh-CN")
      @member.update!(role: "editor", approver: false)
      get @index
      assert_select "main > p", text: /跟进请求/
      assert_select "strong#reviewer-#{mine.id}", text: /本工作区另一位有审批权的成员/
      get @index, params: { kind: "sequences" }
      assert_select "main", text: /提交人以外|此版本由你提交/, count: 0
      assert_equal [ target, target ], calls

      post select_workspace_path(@other), params: { authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
      assert_response :see_other
      get workspace_reviews_path(@other)
      assert_equal [ target, target, @other.id ], calls
      assert_select "main > p", text: /查看不会改变审批状态/
      assert_select "li a[aria-describedby], .review-state strong", count: 0
      get workspace_guide_path(@other)
      assert_select "ol li strong", count: 0
      assert_equal "pending", mine.reload.status
    end
  end

  test "history and refresh keep the decision and results when independent approval is now required" do
    active = HeldBroadcasts.seed(@workspace, @user).sole
    scheduled = submit_request(status: "approved")
    scheduled.update!(schedule_state: "scheduled", scheduled_by_id: @user.id)
    submit_request(@other, status: "approved", name: "Other issue")
    independent = submit_request(status: "approved")
    reviewer = User.create!(email_address: "approver@example.test", password: SecureRandom.hex(16))
    independent.update!(decided_by: reviewer, decided_at: Time.current)
    calls = []
    rules = RelayMill::ExtensionRegistry.new
    rule = Object.new
    target = @workspace.id
    rule.define_singleton_method(:separate_reviewer?) { |id| calls << id; id == target }
    rules.register(:review, rule)
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
        get @index, params: { view: "history" }
        assert_equal [ target ], calls
        assert_select ".review-state span", text: "Approved", count: 3
        assert_select ".review-state strong", text: /Independent approval missing/, count: 2
        assert_select ".review-state strong", text: /Schedule will not run/, count: 1
        assert_select "a[href=?]", workspace_broadcast_approval_path(@workspace, active.broadcast_id, active)
        refute_match(/Other issue|example\.test|private body|private-sender|private-target/i, response.body)
        @user.update!(locale: "zh-CN")
        get @index, params: { view: "history" }
        assert_select ".review-state strong", text: /缺少独立审批/, count: 2
        assert_select ".review-state strong", text: /原排期不会执行/, count: 1
        path = workspace_broadcast_path(@workspace, active.broadcast_id)
        [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
          get path, headers: headers
          assert_select "#broadcast-status", text: /缺少独立审批 · 等待确认/
          assert_select "#broadcast-status", text: /发送中/, count: 0
          assert_select "#broadcast-status a[href=?]", workspace_broadcast_approval_path(@workspace, active.broadcast_id, active)
          assert_select '#delivery-summary[data-review-blocked="true"]'
        end
      end
    end
    get @index, params: { view: "history" }
    assert_select ".review-state strong", count: 0
    assert_equal "approved", active.reload.status
  end

  test "inactive reminders follow the current reviewer rule without replacing historical decisions" do
    held, finished = HeldBroadcasts.seed(@workspace, @user, count: 2)
    finished.broadcast.deliveries.update_all(status: "provider_accepted")
    reviewer = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(16))
    schedule = lambda do |space, name, by, at|
      request = submit_request(space, name: name, status: "approved")
      request.update!(schedule_state: "scheduled", scheduled_by_id: @user.id, decided_by: by, decided_at: at)
      request
    end
    missing = schedule.call(@workspace, "No reviewer", nil, Time.current)
    schedule.call(@workspace, "No time", reviewer, nil)
    18.times { schedule.call(@workspace, "Earlier decision", @user, Time.current) }
    schedule.call(@other, "Another workspace", @user, Time.current)
    schedule.call(@workspace, "Independent decision", reviewer, Time.current)
    submit_request(status: "approved", name: "Unscheduled")
    replaced = schedule.call(@workspace, "Already replaced", @user, Time.current)
    replaced.update!(status: "superseded")
    replaced.dup.update!(status: "approved", decided_by: reviewer)
    @member.update!(role: "viewer")
    calls = []
    rules = RelayMill::ExtensionRegistry.new
    rule = Object.new
    target = @workspace.id
    rule.define_singleton_method(:separate_reviewer?) { |id| calls << id; id == target }
    rules.register(:review, rule)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      stub_const(RelayMill::Reviews, :DecisionRules, rules) do
        { "en" => [ /Check 21 inactive/, /independent review/i, /Schedule will not run/, /Check recipient results/ ],
          "zh-CN" => [ /核对 21 项/, /独立审批/, /原排期不会执行/, /请核对收件人结果/ ] }.each do |locale, (summary, hint, stopped, results)|
          @user.update!(locale:)
          calls.clear
          get root_path
          assert_select "#inactive-broadcasts a", text: summary
          assert_equal [ target ], calls
          get css_select("#inactive-broadcasts a").sole["href"]
          assert_select "#inactive-filter", text: hint
          assert_select ".review-state strong", text: stopped, count: 20
          assert_select "a[href=?]", workspace_broadcast_approval_path(@workspace, missing.broadcast_id, missing)
          refute_match(/Another workspace|Independent decision|Unscheduled|Already replaced|private-target/i, response.body)
          get css_select(".review-pages a").sole["href"]
          assert_select "li", count: 1
          assert_select ".review-state strong", text: results
          assert_select "a[href=?]", workspace_broadcast_approval_path(@workspace, held.broadcast_id, held)
          assert_equal [ target ] * 3, calls
        end
      end
      get root_path
      assert_select "#inactive-broadcasts", count: 0
      get @index, params: { view: "history", inactive: 1 }
      assert_select "li", count: 0
    end
    assert_equal "approved", held.reload.status
    assert_equal "scheduled", missing.reload.schedule_state
  end

  test "inactive broadcast reminders are read only and scoped to the selected workspace and language" do
    stale = submit_request(status: "superseded")
    stale.update!(schedule_state: "scheduled", scheduled_by_id: @user.id)
    revoked = HeldBroadcasts.seed(@workspace, @user).sole
    revoked.update!(status: "revoked", revoked_by: @user, revoked_at: Time.current)
    submit_request(@other, status: "revoked", name: "Other issue").update!(schedule_state: "scheduled", scheduled_by_id: @user.id)
    submit_request(name: "New draft")
    @member.update!(role: "viewer")
    @other.memberships.create!(user: @user, role: "admin", approver: true)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      { "en" => [ /Check 2 inactive/, "Schedule will not run", "Check recipient results" ],
        "zh-CN" => [ /核对 2 项/, "原排期不会执行", "请核对收件人结果" ] }.each do |locale, (summary, schedule, results)|
        @user.update!(locale:)
        get root_path
        assert_select "#inactive-broadcasts a", text: summary
        refute_match(/First bulletin|Private issue|Other issue/, response.body)
        get css_select("#inactive-broadcasts a").sole["href"]
        assert_response :success
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_select "#inactive-filter", text: /Do not resend|切勿整批重发/
        assert_select "li", count: 2
        assert_select ".review-state strong", text: schedule
        assert_select ".review-state strong", text: results
        [ stale, revoked ].each do |item|
          assert_select "li a[href=?]", workspace_broadcast_approval_path(@workspace, item.broadcast_id, item)
        end
        assert_select "main form, main button", count: 0
        assert_select ".review-kinds a[aria-current=page] span", text: /1 pending|1 项待审批/
        refute_match(/Other issue|New draft|example\.test|Private reader|Private subject|private-target/, response.body)
        get css_select("#inactive-filter a").sole["href"]
        assert_select "#inactive-filter", count: 0
        assert_select ".review-state strong", count: 2
      end
      get workspace_reviews_path(@other), params: { view: "history", inactive: 1 }
      assert_response :success
      assert_select "form[action=?]", workspace_switch_path
      refute_includes response.body, "Other issue"
    end
    assert_equal "superseded", stale.reload.status
    assert_equal "revoked", revoked.reload.status
  end

  test "a replacement approval or revocation after full acceptance needs no inactive schedule reminder" do
    @member.update!(approver: true)
    setup_audience(@workspace, @user)
    accepted = @attempts.first.delivery.broadcast_approval
    assert_equal :ok, accepted.revoke!(@user)
    stale = submit_request(status: "superseded")
    stale.update!(schedule_state: "scheduled", scheduled_by_id: @user.id)
    stale.dup.update!(status: "approved", decided_by: @user, decided_at: Time.current)
    submit_request(status: "revoked")

    get root_path
    assert_select "#inactive-broadcasts", count: 0
    get @index, params: { view: "history" }
    assert_select ".review-state span", text: "Revoked", count: 2
    assert_select ".review-state strong", count: 0
    get @index, params: { view: "history", inactive: 1 }
    assert_select "li", count: 0
    assert_select "p", text: "No inactive broadcasts need review."
  end

  test "only inactive broadcast history is paged when following the reminder" do
    21.times { submit_request(status: "revoked").update!(schedule_state: "scheduled", scheduled_by_id: @user.id) }
    submit_request(status: "approved")
    get @index, params: { view: "history", inactive: 1 }
    assert_select "li", count: 20
    get css_select(".review-pages a").sole["href"]
    assert_select ".review-state strong", text: "Schedule will not run", count: 1
    get css_select(".review-pages a").sole["href"]
    assert_select "#inactive-filter"
    assert_select "li", count: 20
    [ { view: "pending", inactive: "1" }, { view: "history", inactive: "all" },
      { kind: "sequences", view: "history", inactive: "1" } ].each do |values|
      get @index, params: values
      assert_response :bad_request
    end
  end

  test "a name is escaped and approval rights are distinct from workspace roles" do
    submit_request(name: "<b>Draft</b>")
    @member.update!(role: "viewer", approver: true)
    get @index
    assert_select "li a b", count: 0
    assert_select "li a", text: /<b>Draft<\/b>/
    assert_select "p", text: /before deciding/
    @member.update!(approver: false)
    get @index
    assert_select "p", text: /designated reviewer/
    assert_select ".guide-warning", count: 0
    @member.update!(role: "admin")
    reviewer = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(16))
    @workspace.memberships.create!(user: reviewer, role: "viewer", approver: true)
    get @index
    assert_select ".guide-warning", count: 0
    assert_no_match(/reviewer@example/, response.body)
  end

  test "history links to the requested revision and language follows the current member" do
    @member.update!(approver: true)
    setup_audience(@workspace, @user)
    sequence = @workspace.sequences.create!(name: "Start")
    first = SequenceVersion.submit!(sequence, @user, attributes: @fields, steps: @steps)
    second = SequenceVersion.submit!(sequence, @user, attributes: @fields, steps: @steps, replaces: first.id)
    @user.update!(locale: "zh-CN")
    @member.update!(approver: false)
    baseline = [ Delivery.count, DeliveryAttempt.count, DeliveryReceipt.count, SequenceEnrollment.count ]
    get root_path
    assert_select "#pending-reviews[data-total='1']" do
      assert_select "h2", text: "共 1 项待审批"
      assert_select "a[href=?][data-count='1']", workspace_reviews_path(@workspace, kind: "sequences", view: "pending")
    end
    get workspace_reviews_path(@other), params: { kind: "sequences" }
    assert_response :not_found
    get @index, params: { kind: "sequences" }
    assert_select 'html[lang="zh-CN"]'
    assert_select "a[href=?]", review_workspace_sequence_path(@workspace, sequence, second), text: "Start · 版本 2"
    assert_select "li", count: 1
    assert_select ".review-kinds a[aria-current=page]", text: /1 项待审批/
    assert_no_match(/Your field guide|example\.test/, response.body)
    get @index, params: { kind: "sequences", view: "history" }
    assert_select "a[href=?]", review_workspace_sequence_path(@workspace, sequence, first), text: "Start · 版本 1"
    assert_select ".review-state", text: /已失效/
    assert_select "li", count: 1
    assert_equal "pending", second.reload.status
    assert_equal baseline, [ Delivery.count, DeliveryAttempt.count, DeliveryReceipt.count, SequenceEnrollment.count ]
  end

  test "pagination excludes other workspaces and keeps old decisions out of pending results" do
    records = Array.new(21) { submit_request }
    submit_request(@other)
    %w[approved rejected revoked superseded].each { |state| submit_request(status: state) }
    get @index
    assert_select "li", count: 20
    assert_select ".review-kinds span", text: "21 pending"
    next_page = css_select(".review-pages a").first["href"]
    records.second.update!(status: "superseded")
    get next_page
    assert_select "li", count: 1
    assert_select "a[href=?]", workspace_broadcast_approval_path(@workspace, records.first.broadcast_id, records.first)
    get @index, params: { view: "history" }
    assert_select "li", count: 5
    assert_select ".review-state span", text: "Superseded", count: 2
    assert_select ".review-state span", text: "Pending", count: 0
    [ { view: "all" }, { kind: "elsewhere" }, { before: "0" }, { before: "1" * 25 }, { before: [ "1" ] } ].each do |values|
      get @index, params: values
      assert_response :bad_request
    end
  end

  private

  def submit_request(space = @workspace, status: "pending", name: "First bulletin", author: @user)
    broadcast = space.broadcasts.create!(name: name, topic: "news", channel_type: "email")
    broadcast.broadcast_approvals.create!(status: status, submitted_by: author,
      intent: { body_markdown: "private body" }, intent_digest: SecureRandom.hex(32),
      snapshot: [ [ "private-target" ] ], sender: { name: "private-sender" })
  end
end
