require_relative "../config/environment"
require "rails/test_help"
require_relative "support/held_broadcasts"

class WorkspaceGuideTest < ActionDispatch::IntegrationTest
  setup do
    @pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "guide-#{SecureRandom.hex(6)}"
    @user = User.create!(email_address: "private@example.test", password: SecureRandom.hex(16))
    @workspace = Workspace.create!(name: "Private studio")
    @other = Workspace.create!(name: "Other studio")
    @member = @workspace.memberships.create!(role: "admin", user: @user)
    @guide = workspace_guide_path(@workspace)
    get @guide
    assert_redirected_to new_session_path
    follow_redirect!
    post session_path, params: { email_address: @user.email_address, password: @user.password,
      authenticity_token: css_select('meta[name="csrf-token"]').first["content"] }
    assert_redirected_to @guide
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
    ENV["RELAYMILL_PAUSE_DISPATCH"] = @pause
  end

  test "today puts the latest unconfirmed broadcasts first and keeps saved schedules separate" do
    request = HeldBroadcasts.seed(@workspace, @user).sole
    HeldBroadcasts.seed(@other, @user)
    scheduled(@workspace)
    scheduled(@other)
    assert_no_difference [ "DeliveryAttempt.count", "Delivery.count", "SolidQueue::Job.count" ] do
      get root_path
      assert_select ".today-held a", count: 1
      assert_select ".today-held a[href=?]", "#{path(request)}?results=unconfirmed#delivery-report", text: /2 unconfirmed/
      assert_select ".today-waiting a[href=?]", "#{@guide}#scheduled-broadcasts", text: /one saved schedule/
      assert_select ".compose-link[href=?]", "#{workspace_broadcasts_path(@workspace)}#new-broadcast"
      assert_select ".workspace-rail nav a[aria-current=page]", text: "Today", count: 1
      refute_match(/Private (issue|content|reader|subject)|example\.test|Sensitive/, response.body)
      @member.update!(role: "viewer")
      get root_path
      assert_select ".compose-link, .workspace-rail a[href='/admin']", count: 0
      assert_select ".today-held a", count: 1
    end
  end

  test "today pages unconfirmed requests without mixing workspaces or losing older results" do
    HeldBroadcasts.seed(@other, @user, count: 2)
    requests = HeldBroadcasts.seed(@workspace, @user, count: 7).reverse
    @member.update!(role: "viewer")
    reports = requests.map { |item| "#{path(item)}?results=unconfirmed#delivery-report" }
    assert_no_difference [ "DeliveryAttempt.count", "Delivery.count", "SolidQueue::Job.count" ] do
      get root_path
      assert_select "#held-heading[tabindex='-1']", text: "Latest broadcasts with unconfirmed results"
      assert_equal reports.first(3), held_reports
      assert_select ".today-held a[rel=first], .compose-link", count: 0
      older = css_select(".today-held a[rel=next]").sole["href"]
      assert_equal root_path(held_before: requests[2].id, anchor: "held-heading"), older

      # Feedback can change the previous page between reads.
      requests[1].broadcast.deliveries.where(status: "unknown").update_all(status: "delivered")
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      get older
      assert_response :success
      assert_match(/no-store/, response.headers.fetch("Cache-Control"))
      assert_equal reports[3, 3], held_reports
      assert_select ".today-held a", text: /2 unconfirmed/, count: 3
      assert_select ".today-held a[rel=first]", text: "Back to latest"
      last = css_select(".today-held a[rel=next]").sole["href"]
      @user.update!(locale: "zh-CN")
      get last
      assert_select "#held-heading", text: "较早有结果待确认的广播"
      assert_equal [ reports.last ], held_reports
      assert_select ".today-held a[rel=next], .today-held form", count: 0
      requests.last.broadcast.deliveries.where(status: "unknown").update_all(status: "delivered")
      get last
      assert_empty held_reports
      assert_select ".today-held p", text: "较早的广播中已没有待确认的结果。"
      assert_select ".today-held a[rel=first]", text: "返回最新"
      get css_select(".today-held a").sole["href"]
      assert_equal reports.values_at(0, 2, 3), held_reports
      assert_select ".today-held a[rel=next]", text: "查看更早的广播"
    end
  end

  test "today shows a continuation only when an older request is unconfirmed" do
    HeldBroadcasts.seed(@other, @user)
    HeldBroadcasts.seed(@workspace, @user, count: 3)
    get root_path
    assert_equal 3, held_reports.length
    assert_select ".today-held a[rel=next]", count: 0
    [ "0", "-1", "invalid", "9223372036854775808", [ "1" ] ].each do |value|
      get root_path, params: { held_before: value }
      assert_response :bad_request
    end
  end

  test "member navigation follows the session and leaves the private help sheet standalone" do
    @other.memberships.create!(user: @user, role: "admin")
    @member.update!(role: "viewer")
    get workspace_contacts_path(@workspace)
    assert_select ".workspace-rail nav a[aria-current=page]", text: "Contacts", count: 1
    assert_select ".workspace-rail a[href=?]", workspace_ses_channel_path(@workspace), count: 0
    assert_select ".workspace-rail a[href=?]", workspace_draft_proposals_path(@workspace), count: 0
    assert_select ".workspace-rail form", count: 0
    assert_select ".dispatch-wire.held strong", text: "Dispatch is paused"
    get @guide
    assert_select ".workspace-rail, .dispatch-wire", count: 0
    get workspace_reviews_path(@other)
    assert_select ".workspace-rail, .dispatch-wire", count: 0
    assert_select "form[action=?]", workspace_switch_path
    get new_session_path
    assert_select ".workspace-rail, .dispatch-wire", count: 0
  end

  test "restore review identifies the held copy when the dispatch switch is absent or zero" do
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    ENV.delete("RELAYMILL_PAUSE_DISPATCH")
    get root_path
    assert_select ".restore-review", text: /Restored copy.*Dispatch paused/
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    get new_session_path(locale: "zh-CN")
    assert_select ".restore-review", text: /恢复副本.*投递已暂停/
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "a paused restore identifies itself on the workspace and login pages in both languages" do
    previous = ENV.delete("RELAYMILL_RESTORE_REVIEW")
    review = Rails.application.config.x.restore_review
    original = review.checkpoint_at
    review.checkpoint_at = nil
    get root_path
    assert_select ".restore-review", count: 0
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    get root_path
    assert_select ".restore-review", text: /Restored copy.*Dispatch paused/
    assert_select ".restore-review small", text: /Snapshot only/
    assert_select ".restore-review time", count: 0
    @user.update!(locale: "zh-CN")
    get root_path
    assert_select ".restore-review", text: /恢复副本.*投递已暂停/
    get workspace_draft_proposals_path(@workspace)
    assert_response :success
    assert_select 'html[lang="zh-CN"] .restore-review', text: /恢复副本.*投递已暂停/
    assert_select ".restore-review small", text: /仅含快照/
    review.checkpoint_at = Time.iso8601("2026-12-16T14:30:12.345678+08:00")
    get new_session_path(locale: "zh-CN")
    assert_select ".restore-review", text: /恢复副本/
    assert_select ".restore-review small", text: /已重放变更.*检查点/
    assert_select '.restore-review time[datetime="2026-12-16T06:30:12.345678Z"]', text: "2026-12-16 06:30:12 UTC"
    get new_session_path(locale: "en")
    assert_select ".restore-review small", text: /Changes replayed.*checkpoint/
    assert_select ".restore-review time", text: "2026-12-16 06:30:12 UTC"
    assert_select ".restore-review small", text: /Snapshot only/, count: 0
    ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
    get root_path
    assert_select ".restore-review", count: 0
  ensure
    review.checkpoint_at = original
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "instance navigation requires an operator and an installed view, independently of workspace roles" do
    original = WorkspacesController.view_paths
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "workspaces"))
      File.write(File.join(dir, "workspaces", "_instance_navigation.html.erb"), '<a href="/instance-tools">Tools</a>')
      WorkspacesController.prepend_view_path(dir)
      get root_path
      assert_response :success
      assert_select "a[href='/instance-tools']", count: 0

      InstanceBootstrap.create!(id: 1, operator: @user, expires_at: Time.current)
      @member.update!(role: "viewer")
      get root_path
      assert_select ".home-bar a[href='/instance-tools']", count: 1
      assert_select "a[href='/admin']", count: 0
      @member.destroy!
      get root_path
      assert_select ".home-bar a[href='/instance-tools']", count: 1
      assert_equal "no-store", response.headers["Cache-Control"]
    ensure
      WorkspacesController.view_paths = original
    end
    get root_path
    assert_response :success
    assert_select ".home-bar a", count: 0
  end

  test "language follows the signed in member without changing access or the selected workspace" do
    other_user = User.create!(email_address: "teammate@example.test", password: SecureRandom.hex(16))
    @other.memberships.create!(role: "admin", user: @user)
    @member.update!(role: "viewer", approver: true)
    get root_path
    assert_select "html[lang=en] main .workspace-language button[lang=zh-CN]", text: "简体中文"
    patch "/account/language", params: { locale: "zh-CN", user_id: other_user.id, workspace_id: @other.id,
      role: "admin", approver: false, authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    assert_response :see_other
    follow_redirect!
    assert_equal "zh-CN", @user.reload.locale
    assert_equal "en", other_user.reload.locale
    assert_equal [ "viewer", true ], [ @member.reload.role, @member.approver? ]
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "html[lang=zh-CN] h1", text: @workspace.name
    assert_select "a[href=?]", workspace_contacts_path(@workspace), text: "联系人"
    assert_select "a[href=?]", workspace_reviews_path(@workspace), text: "审批请求"
    assert_select ".guide-entry strong", text: "已暂停投递"
    assert_select "a[href='/admin'], a[href=?]", workspace_ses_channel_path(@workspace), count: 0
    assert_select ".workspace-language button[lang=en]", text: "English"
    get @guide, params: { locale: "en" }
    assert_select "html[lang=en]"
    get root_path, params: { locale: "en" }
    assert_select "html[lang=zh-CN]"
    patch "/account/language", params: { locale: "en", authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    assert_redirected_to root_path
    assert_equal "en", @user.reload.locale
  end

  test "the language form rejects unsupported inputs and never creates a workspace" do
    @member.destroy!
    get root_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    [ "fr", [ "zh-CN" ], { code: "en" }, "" ].each do |value|
      patch "/account/language", params: { locale: value, authenticity_token: token }
      assert_response :bad_request
    end
    assert_equal "en", @user.reload.locale
    assert_no_difference [ "Workspace.count", "Membership.count" ] do
      patch "/account/language", params: { locale: "zh-CN", authenticity_token: token }
      assert_redirected_to root_path
      follow_redirect!
      assert_select "h1", text: "你的工作区"
      assert_select "a[href=?]", @guide, count: 0
      post workspaces_path, params: { name: "  ", authenticity_token: token }
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: "请输入工作区名称。"
      assert_equal "no-store", response.headers["Cache-Control"]
    end
  end

  test "the active membership is required even for a bookmarked link" do
    @other.memberships.create!(role: "admin", user: @user)
    get workspace_guide_path(@other)
    assert_response :success
    assert_select "form[action=?]", workspace_switch_path
    assert_select ".workspace-guide", count: 0
    get root_path
    assert_select "a[href=?]", @guide
    assert_select ".guide-entry strong", text: "Dispatch is paused"
    @member.destroy!
    get @guide
    assert_response :not_found
    get root_path
    assert_select ".guide-entry", count: 0
    assert_select "p", text: /choose a workspace/i
  end

  test "a local note carries no identifiers or untrusted values and changing language is temporary" do
    scheduled(@workspace)
    get @guide, params: { locale: "zh-CN", message: "private" }
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select 'html[lang="zh-CN"]'
    assert_select "textarea[readonly]", text: /管理员 · 无审批权限\s+已暂停投递/
    assert_select "a[href=?]", workspace_ses_channel_path(@workspace)
    assert_select "form, button, a[href^='http'], a[href^='mailto']", count: 0
    assert_no_match(/private|example\.test|sensitive/i, response.body)
    assert_equal "en", @user.reload.locale
    get @guide, params: { locale: "invalid" }
    assert_select 'html[lang="en"]'
    assert_select "textarea", text: /Administrator · No approval rights/
    assert_select "summary", text: "Did the email go out?"
    assert_select "p", text: /Do not resend/
  end

  test "viewers see the account's local preparation label and receipt advice in the guide language" do
    @member.update!(role: "viewer", approver: false)
    %w[en zh-CN].each do |account|
      @user.update!(locale: account)
      %w[en zh-CN].each do |locale|
        get @guide, params: { locale: }
        assert_response :success
        assert_select ".guide-faq span[lang=?]", account, text: I18n.t!("approval.local", locale: account)
        if locale == "en"
          assert_select ".guide-faq p", text: /sends no marketing email/
          assert_select ".guide-faq p", text: /Do not resend.*keep dispatch paused.*original attempt number/
          assert_select ".guide-faq p", text: /acceptance does not confirm delivery.*mail server.*does not prove inbox placement or readership/
        else
          assert_select ".guide-faq p", text: /不会发送营销邮件/
          assert_select ".guide-faq p", text: /切勿重发.*保持停发.*原尝试编号/
          assert_select ".guide-faq p", text: /受理不能证明送达.*收件服务器已接收.*不能证明邮件进了收件箱或有人阅读/
        end
        assert_equal account, @user.reload.locale
      end
    end
  end

  test "a temporary guide language identifies the account language before reviewing access or mail" do
    original = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    HeldBroadcasts.seed(@workspace, @user)
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "SolidQueue::Job.count", "McpToken.count" ] do
      { "en" => [ "zh-CN", /账号语言（英语）/ ], "zh-CN" => [ "en", /account language, Simplified Chinese/ ] }.each do |account, (temporary, hint)|
        @user.update!(locale: account)
        get @guide, params: { locale: temporary, message: "not-for-display" }
        assert_response :success
        assert_select "main[lang=?] #guide-language", temporary, text: hint
        assert_no_match(/not-for-display/, response.body)
        access = css_select("#restore-checks a").first["href"]
        report = css_select('#started-broadcasts a[href*="results=unconfirmed"]').first["href"]
        get access.split("#").first
        assert_select "html[lang=?] #restore-grants", account
        assert_equal "no-store", response.headers["Cache-Control"]
        get css_select("#schedule-reminder a").sole["href"].split("#").first
        assert_select "main.workspace-guide[lang=?]", account
        assert_select "#guide-language", count: 0
        get report.split("#").first
        assert_select "#delivery-report[lang=?] details[open]", account
        assert_equal account, @user.reload.locale
        [ account, "unsupported", nil ].each do |locale|
          get @guide, params: { locale: }
          assert_select "#guide-language", count: 0
        end
      end
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = original
  end

  test "viewer advice respects separate approval rights and editor instructions avoid admin actions" do
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    @member.update!(role: "viewer", approver: true)
    get @guide
    assert_select ".guide-role", text: "Viewer · Can review approvals"
    assert_select "a[href=?]", workspace_ses_channel_path(@workspace), count: 0
    assert_select "li", text: /An editor or administrator/
    assert_select ".guide-status h2", text: "Dispatch is not paused"
    @user.update!(locale: "zh-CN")
    @member.update!(role: "editor", approver: false)
    get @guide
    assert_select ".guide-role", text: "编辑 · 无审批权限"
    assert_select "a[href=?]", workspace_ses_channel_path(@workspace), count: 0
    assert_select "li", text: /主题键/
    assert_select "textarea", text: /未暂停投递/
  end

  test "revoking scheduling access points to existing schedules even after a role change" do
    waiting = scheduled(@workspace)
    other = scheduled(@other)
    McpToken.issue!(@member, writable: true, broadcast_scheduling: true)
    token = McpToken.find_by!(membership: @member)
    @member.update!(role: "viewer")
    @user.update!(locale: "zh-CN")
    tokens = workspace_mcp_tokens_path(@workspace)
    schedules = "#{@guide}#scheduled-broadcasts"
    get tokens
    assert_select "a[href=?]", schedules, count: 1
    assert_select "button[aria-describedby=schedule-reminder]", count: 1
    assert_select "#schedule-reminder a[href=?]", "#{@guide}#scheduled-broadcasts"
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "BroadcastApproval.count" ] do
      delete workspace_mcp_token_path(@workspace, token),
        params: { authenticity_token: css_select('meta[name="csrf-token"]').first["content"] }
      assert_redirected_to tokens
      follow_redirect!
      assert_select "[role=status] #schedule-reminder", text: /不会取消已有排期/
      assert_select "#schedule-reminder a[href=?]", "#{@guide}#scheduled-broadcasts", text: "核对已保存的广播排期"
      assert_select "a[href=?]", schedules, count: 1
      assert_select "li time", count: 0
      get @guide
      assert_select "#scheduled-broadcasts a[href=?]", path(waiting)
      assert_select "#scheduled-broadcasts ul li a", count: 1
      assert_equal "scheduled", waiting.reload.schedule_state
      assert_equal "scheduled", other.reload.schedule_state
      get tokens
      assert_select "#schedule-reminder", count: 0
      assert_select "a[href=?]", schedules, text: "核对已保存的广播排期", count: 1
      get @guide
      history = workspace_reviews_path(@workspace, kind: "broadcasts", view: "history")
      assert_select "#scheduled-broadcasts a[href=?]", history, text: "审批历史", count: 1
      get history
      assert_select "a[href=?]", path(waiting)
      assert_select "a[href=?]", path(other), count: 0
    end
  end

  test "a restored revocation identifies the copy and keeps the workspace schedule separate" do
    original = ENV["RELAYMILL_RESTORE_REVIEW"]
    waiting = scheduled(@workspace)
    other = scheduled(@other)
    tokens = workspace_mcp_tokens_path(@workspace)
    saved = waiting.attributes
    scheduled_at = waiting.broadcast.scheduled_at
    messages = {
      "en" => [ /revoked on this copy only.*original instance/, /no active personal tokens.*on this copy/,
        /request numbers and UTC times.*original instance/ ],
      "zh-CN" => [ /仅在此副本上撤销.*原实例/, /此副本.*没有有效的个人令牌/, /原实例.*审批单号和 UTC 时间/ ]
    }

    messages.each do |locale, (notice, empty, guide)|
      @user.update!(locale: locale)
      ENV.delete("RELAYMILL_RESTORE_REVIEW")
      McpToken.issue!(@member, writable: true, broadcast_scheduling: true)
      token = McpToken.active.sole
      ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
      get tokens
      assert_select "li .mcp-origin time[datetime=?]", token.created_at.utc.iso8601
      assert_select "button[aria-describedby=schedule-reminder]", count: 1
      assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "BroadcastApproval.count", "SolidQueue::Job.count" ] do
        delete workspace_mcp_token_path(@workspace, token),
          params: { authenticity_token: css_select('meta[name="csrf-token"]').first["content"] }
        assert_redirected_to tokens
        follow_redirect!
        assert_select "[role=status][autofocus]", text: notice
        assert_select "[role=status]", text: /##{token.id}/
        assert_select "[role=status] #schedule-reminder a[href=?]", "#{@guide}#scheduled-broadcasts"
        assert_select "h2", text: locale == "en" ? "My active personal tokens on this copy" : "我在此副本上的有效个人令牌"
        assert_select "p", text: empty
        assert_select "li .mcp-origin", count: 0
        get @guide
        assert_select "#scheduled-broadcasts p", text: guide
        assert_select "#scheduled-broadcasts li", count: 1
        assert_select "#scheduled-broadcasts li a[href=?]", path(waiting)
        assert_select "#scheduled-broadcasts li time", text: scheduled_at.utc.strftime("%Y-%m-%d %H:%M UTC")
        assert token.reload.revoked_at
        assert_equal saved, waiting.reload.attributes
        assert_equal "scheduled", other.reload.schedule_state
      end
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = original
  end

  test "restore checks link to this member and only the reports available in this workspace" do
    original = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    @member.update!(role: "viewer")
    HeldBroadcasts.seed(@other, @user)
    tokens = workspace_mcp_tokens_path(@workspace)
    get tokens
    assert_select "#schedule-reminder a[href=?]", "#{@guide}#scheduled-broadcasts"
    assert_select "li .mcp-origin", count: 0
    get @guide
    assert_select "#restore-checks a", count: 1
    assert_select "#restore-checks a[href=?]", "#{tokens}#restore-grants"
    assert_select "#scheduled-broadcasts strong", text: /no approved email broadcasts/
    request = HeldBroadcasts.seed(@workspace, @user).sole
    waiting = scheduled(@workspace)
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "SolidQueue::Job.count", "McpToken.count" ] do
      get @guide, params: { locale: "zh-CN" }
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "#restore-checks a", count: 2
      assert_select "#restore-checks a[href=?]", "#{tokens}#restore-grants", text: "核对我的 MCP 访问权限"
      assert_select "#restore-checks a[href='#started-broadcasts']", text: "核对广播投递"
      assert_select "#scheduled-broadcasts a[href=?]", path(waiting)
      assert_select "#started-broadcasts a[href=?]", "#{path(request)}?results=unconfirmed#delivery-report"
      assert_select "form, button, #sequence-deliveries", count: 0
      assert_no_match(/example\.test|Private|synthetic/, response.body)
      assert_equal "scheduled", waiting.reload.schedule_state
      get @guide, params: { deliveries_before: request.id }
      assert_select "#restore-checks a[href='#started-broadcasts']"
      assert_select "#started-broadcasts a", text: "Latest delivery reports"
      ENV.delete("RELAYMILL_RESTORE_REVIEW")
      get @guide
      assert_select "#restore-checks", count: 0
      assert_select "#started-broadcasts li", count: 1
      get tokens
      assert_select "#schedule-reminder", count: 0
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = original
  end

  test "the review list pages only current scheduled approvals without changing delivery state" do
    approvals = Array.new(11) { scheduled(@workspace) }
    scheduled(@other)
    scheduled(@workspace, status: "revoked")
    scheduled(@workspace, state: "sending")
    scheduled(@workspace, state: nil)
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "BroadcastApproval.count" ] do
      get @guide
      assert_equal approvals.reverse.take(10).map { |request| path(request) }, css_select("ul li a").map { |a| a["href"] }
      assert_select "ul time", count: 10
      get @guide, params: { before: approvals.second.id }
      assert_select "ul li a", count: 1
      assert_select "a[href=?]", path(approvals.first)
      assert_select "a", text: "Latest requests"
      get @guide, params: { before: "1" * 30 }
      assert_response :bad_request
    end
  end

  test "saved schedules flag missing independent decisions on the visible page only" do
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    reviewer = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(16))
    older = scheduled(@workspace)
    older.update!(decided_by: @user, decided_at: Time.current)
    independent = Array.new(8) { scheduled(@workspace).tap { |row| row.update!(decided_by: reviewer, decided_at: Time.current) } }
    undated = scheduled(@workspace)
    undated.update!(decided_by: reviewer)
    missing = scheduled(@workspace)
    missing.update!(decided_at: Time.current)
    foreign = scheduled(@other)
    calls = []
    rules = RelayMill::ExtensionRegistry.new
    rule = Object.new
    target = @workspace.id
    rule.define_singleton_method(:separate_reviewer?) { |id| calls << id; id == target }
    rules.register(:review, rule)
    decisions = -> { BroadcastApproval.order(:id).pluck(:status, :decided_by_id, :decided_at, :schedule_state, :updated_at) }
    before = decisions.call

    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      stub_const(RelayMill::Reviews, :DecisionRules, rules) do
        get @guide
        assert_response :success
        assert_select "#scheduled-broadcasts li", count: 10
        assert_select "#scheduled-broadcasts li strong", text: "Independent approval missing · Schedule will not run", count: 2
        assert_equal [ target ], calls
        [ missing, undated ].each do |request|
          assert_select "#scheduled-broadcasts a[href=?][aria-describedby=?] ~ strong", path(request), "schedule-warning-#{request.id}", count: 1
        end
        assert_select "#scheduled-broadcasts a[href=?]", path(foreign), count: 0
        assert_select "#scheduled-broadcasts li a[aria-describedby]", count: 2
        assert_select "#scheduled-broadcasts li time", count: 10
        refute_match(/Sensitive|reviewer@example\.test|Private/, css_select("#scheduled-broadcasts").sole.text)

        ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
        get @guide, params: { before: independent.first.id, locale: "zh-CN" }
        assert_equal [ target, target ], calls
        assert_select "ol li strong", text: /提交人以外的审批人/
        assert_select "ol li", text: /联系实例运营者确认指定审批人/
        assert_select ".restore-review"
        assert_select "#scheduled-broadcasts li", count: 1
        assert_select "#scheduled-broadcasts a[href=?] ~ strong", path(older), text: "缺少独立审批 · 原排期不会执行"
        assert_select "#scheduled-broadcasts li time", count: 1
        get @guide, params: { before: older.id }
        assert_equal [ target ] * 3, calls
        assert_select "#scheduled-broadcasts li", count: 0
        assert_select "ol li strong", text: /reviewer other than the submitter/
      end

      get @guide
      assert_select "#scheduled-broadcasts li", count: 10
      assert_select "#scheduled-broadcasts li strong", count: 0
      assert_select "ol li strong", count: 0
      assert_equal before, decisions.call
    end
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "a paused workspace separates started mail from schedules and opens filtered reports" do
    request = HeldBroadcasts.seed(@workspace, @user).sole
    HeldBroadcasts.seed(@other, @user)
    @member.update!(role: "viewer")
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "BroadcastApproval.count", "SolidQueue::Job.count" ] do
      get @guide
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "#scheduled-broadcasts strong", text: /no approved email broadcasts/
      assert_select "#started-broadcasts li", count: 1
      assert_select "#started-broadcasts a[href=?]", "#{path(request)}?results=awaiting_submission#delivery-report", text: /1 awaiting submission/
      assert_select "#started-broadcasts a[href=?]", "#{path(request)}?results=unconfirmed#delivery-report", text: /2 unconfirmed/
      refute response.body.match?(/Private (studio|issue|content|reader|office|subject)|example\.test|synthetic/i)
      assert_select "textarea", text: /unconfirmed|Request #/, count: 0
      get @guide, params: { locale: "zh-CN" }
      assert_select "#started-broadcasts p", text: /不要重发/
      assert_select "#started-broadcasts li", text: /待提交 1 人.*待确认 2 人/m
      assert_select "form, button", count: 0
      get path(request), params: { results: "unconfirmed" }
      assert_select "#delivery-report details[open] article", count: 2
      assert_select ".retry-delivery", count: 0
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      get @guide
      assert_select "#started-broadcasts", count: 0
    end
  end

  test "the paused guide pages started approvals independently and drops settled work" do
    approvals = HeldBroadcasts.seed(@workspace, @user, count: 11)
    scheduled(@workspace)
    last = scheduled(@workspace)
    get @guide, params: { before: last.id, locale: "zh-CN" }
    assert_select "#scheduled-broadcasts li", count: 1
    assert_select "#started-broadcasts li", count: 10
    get css_select("#started-broadcasts a[rel=next]").sole["href"]
    assert_select 'html[lang="zh-CN"]'
    assert_select "#scheduled-broadcasts li", count: 1
    assert_select "#started-broadcasts li", count: 1
    assert_select "#started-broadcasts a[href=?]", "#{path(approvals.first)}?results=unconfirmed#delivery-report"
    get css_select("header a[lang=en]").sole["href"]
    assert_select "#started-broadcasts li", count: 1
    assert_select "#scheduled-broadcasts li", count: 1
    assert_select "#started-broadcasts a[rel=next]", count: 0
    approvals.first.broadcast.deliveries.update_all(status: "delivered")
    get @guide, params: { deliveries_before: approvals.second.id }
    assert_select "#started-broadcasts li", count: 0
    get css_select("#started-broadcasts a").sole["href"]
    assert_select "#started-broadcasts li", count: 10
    assert_select "#started-broadcasts a[rel=next]", count: 0
    Delivery.where(status: "claiming").update_all(marketing: false)
    Delivery.where(status: "unknown").update_all(status: "delivered")
    get @guide
    assert_select "#started-broadcasts", count: 0
    %w[0 invalid 9223372036854775808].each do |value|
      get @guide, params: { deliveries_before: value }
      assert_response :bad_request
    end
  end

  private

  def held_reports
    css_select('.today-held a[href*="results=unconfirmed"]').map { |link| link["href"] }
  end

  def scheduled(workspace, status: "approved", state: "scheduled")
    broadcast = workspace.broadcasts.create!(name: "Sensitive", topic: "test", channel_type: "email", scheduled_at: 1.hour.from_now)
    broadcast.broadcast_approvals.create!(status: status, submitted_by: @user, schedule_state: state, scheduled_by_id: @user.id,
      intent: { body_markdown: "Private" }, intent_digest: SecureRandom.hex(32), snapshot: [], sender: {})
  end

  def path(request)
    workspace_broadcast_approval_path(@workspace, request.broadcast_id, request)
  end
end
