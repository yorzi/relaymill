require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"
require_relative "support/test_log_audit"

class BroadcastApprovalAccessTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::ConstantStubbing

  setup do
    @workspace = Workspace.create!(name: "Review studio")
    password = SecureRandom.hex(16)
    author = User.create!(email_address: "writer@example.test", password: password)
    @member = @workspace.memberships.create!(user: author, role: "editor")
    sender = @workspace.configure_ses!(region: "eu-west-1", from_address: "news@example.test",
      access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
    @draft = @workspace.broadcasts.create!(name: "Review", topic: "updates", channel_type: "email",
      subject: "Studio notes", body_markdown: "Synthetic content", channel_account: sender)
    contact = @workspace.contacts.build(name: "Example reader")
    identity = contact.build_identity(channel_type: "email", address: "reader@example.test")
    contact.save!
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(topic: "updates", address_version: 1, granted_at: 1.day.ago,
      source: "Synthetic form", recorded_by: author)
    @draft.add_recipient!(contact_id: contact.id, identity_id: identity.id)
    @approval = BroadcastApproval.submit!(@draft, author)
    @path = workspace_broadcast_approval_path(@workspace, @draft, @approval)
    get @path
    assert_redirected_to new_session_path
    follow_redirect!
    csrf = css_select('meta[name="csrf-token"]').first["content"]
    post session_path, params: { email_address: author.email_address, password: password, authenticity_token: csrf }
    assert_redirected_to @path
    follow_redirect!
    @token = css_select('meta[name="csrf-token"]').first["content"]
  end

  test "broadcast steps point to the saved copy and audience without offering unconfirmed actions" do
    assert_select "nav.letter-steps[aria-label='Broadcast steps'] li", count: 5
    assert_select ".letter-steps [aria-current=step] a[href='#letter-request']", text: /Review.*Pending/m
    assert_select ".letter-steps a[href='#audience-heading']", text: /1 in saved list/
    assert_select ".letter-steps li > span", count: 2
    assert_select ".letter-steps form, .letter-steps button", count: 0
    refute_includes css_select(".letter-steps").sole.text, @member.user.email_address
    get workspace_broadcast_path(@workspace, @draft)
    assert_select ".letter-steps [aria-current=step] a[href='#letter-copy']"
    assert_select ".letter-steps a[href='#audience-heading']"
    assert_select ".letter-steps a[href='#letter-history']"
    css_select(".letter-steps a").each { |anchor| assert_select anchor["href"], count: 1 }
    @member.update!(role: "viewer")
    @member.user.update!(locale: "zh-CN")
    get workspace_broadcast_path(@workspace, @draft)
    assert_select "nav.letter-steps[aria-label='广播步骤'] a[href=?]", workspace_broadcast_preview_path(@workspace, @draft)
    assert_select ".letter-composition, .letter-steps a[href='#letter-copy']", count: 0
  end

  test "the saved segment shows the full counts and explains why submission is disabled" do
    @draft.update!(segment: @workspace.segments.create!(name: "Readers",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] }))
    path = workspace_broadcast_path(@workspace, @draft)
    get path
    assert_select ".letter-steps a[href='#audience-heading']", text: /1 eligible/
    assert_select ".audience-check meter[value='1'][max='1']"
    assert_select "#letter-audience-help", count: 0
    identity = @workspace.contacts.sole.channel_identities.sole
    identity.update!(subscribed: false)
    get path
    assert_select ".letter-steps a[href='#audience-heading']", text: /1 to review/
    assert_select ".audience-check meter[value='0'][max='1']"
    assert_select ".audience-check li span", text: /Check the recorded consent/
    assert_select "#letter-audience-help a[href='#audience-heading']"
    assert_select "button[disabled][aria-describedby=letter-audience-help]"
    AddressSuppression.create!(workspace: @workspace, channel_type: "email", address_digest: identity.address_digest, reason: "manual")
    get path
    assert_select ".audience-check li span", text: /Keep these contacts out/
  end

  test "the confirmation step uses saved scope and an inactive schedule is never marked current" do
    approval, schedule = ready_to_schedule
    post schedule, params: { authenticity_token: @token }
    assert_select ".letter-steps [aria-current=step] a[href='#schedule-time']"
    assert_select ".letter-steps a[href='#schedule-scope']"
    assert_select ".letter-steps a[href='#delivery-report']", count: 0
    assert_select "#schedule-counts meter[value='1'][max='1']"
    assert_nil approval.reload.schedule_state
    post schedule, params: confirmation
    follow_redirect!
    assert_select ".letter-steps [aria-current=step] a[href='#approval-time']"
    assert_select ".letter-steps a[href='#delivery-report']"
    assert_equal :ok, approval.revoke!(@member.user)
    get workspace_broadcast_approval_path(@workspace, @draft, approval)
    assert_select ".letter-steps [aria-current=step] a[href='#letter-request']"
    assert_select ".letter-steps a[href='#approval-time']", text: /Inactive/
    assert_select ".letter-steps a[href='#delivery-report']"
  end

  test "the submitting reviewer cannot decide through either action in a workspace requiring a second person" do
    @member.update!(approver: true)
    rules = RelayMill::ExtensionRegistry.new
    id = @workspace.id
    rule = Object.new
    rule.define_singleton_method(:separate_reviewer?) { |workspace_id| workspace_id == id }
    rules.register(:local, rule)
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      assert_not RelayMill::Reviews.separate_reviewer?(id + 1)
      get @path
      assert_select ".guide-warning", text: /another designated reviewer/
      assert_no_difference %w[Delivery.count SolidQueue::Job.count] do
        %w[approve reject].each do |verb|
          assert_select "form[action=?]", "#{@path}/#{verb}", count: 0
          post "#{@path}/#{verb}", params: { authenticity_token: @token }
          assert_response :forbidden
          assert_equal "pending", @approval.reload.status
          assert_nil @approval.decided_by_id
          get @path
        end
      end
      other = User.create!(email_address: "second@example.test", password: SecureRandom.hex(16))
      reviewer = @workspace.memberships.create!(user: other, role: "viewer", approver: true)
      assert_equal :ok, @approval.decide!(other, "approved")
      assert_raises(BroadcastApproval::Forbidden) { @approval.decide!(@member.user, "approved") }
      assert_equal other, @approval.reload.decided_by
      assert @approval.check_frozen_recipients!
      reviewer.update!(approver: false)
      assert_raises(BroadcastApproval::Forbidden) { @approval.revoke!(other) }
      assert_equal :ok, @approval.revoke!(@member.user)
      assert_equal other, @approval.reload.decided_by
    end
  end

  test "a policy cannot turn a historic self decision into a new schedule" do
    approval, action = ready_to_schedule(at: 1.minute.ago)
    old = approval.attributes
    rules = RelayMill::ExtensionRegistry.new
    rules.register(:unavailable, Object.new)
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      path = workspace_broadcast_approval_path(@workspace, @draft, approval)
      get path
      assert_select "p[role=alert]", text: /separate reviewer/
      assert_select "form[action=?]", action, count: 0
      assert_select "form[action=?]", "#{path}/revoke"
      post action, params: { authenticity_token: @token }
      assert_response :conflict
      assert_nil approval.reload.schedule_state
      assert_raises(BroadcastApproval::InvalidSubmission) { BroadcastApproval.submit!(@draft, @member.user) }
      assert_equal old, approval.reload.attributes
      assert_equal :ok, approval.revoke!(@member.user)
      assert_equal "pending", BroadcastApproval.submit!(@draft, @member.user).status
    end
  end

  test "a missing saved sender permits preview but blocks submission until a valid save" do
    sender = @draft.channel_account
    @draft.update!(channel_account: nil)
    path = workspace_broadcast_path(@workspace, @draft)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count] do
      { "en" => /choose a broadcast sender/i, "zh-CN" => /选择广播发件人/ }.each do |locale, hint|
        @member.user.update!(locale: locale)
        get path
        assert_select "a[href=?]", workspace_broadcast_preview_path(@workspace, @draft)
        assert_select "#draft-sender-help", text: hint
        assert_select "select#broadcast_channel_account_id[aria-describedby=draft-sender-help] option[value=?]", sender.id.to_s
        assert_select "button[disabled][aria-describedby=draft-sender-help]", count: 1
        assert_select "input[type=submit]:not([disabled])", count: 1
      end

      patch path, params: { authenticity_token: @token, broadcast: { channel_account_id: sender.id, subject: "{{ contact.private }}" } }
      assert_response :unprocessable_content
      assert_nil @draft.reload.channel_account_id
      assert_select "button[disabled][aria-describedby=draft-sender-help]"
      post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
      assert_redirected_to path

      patch path, params: { authenticity_token: @token, broadcast: { channel_account_id: sender.id } }
      assert_redirected_to path
      follow_redirect!
      assert_equal sender.id, @draft.reload.channel_account_id
      assert_select "#draft-sender-help", count: 0
      assert_select "button:not([disabled])", text: "提交审批"
    end
  end

  test "Chinese draft and review preserve the submitted version and separate review permission" do
    digest = @approval.intent_digest
    @member.user.update!(locale: "zh-CN")
    get workspace_broadcasts_path(@workspace)
    assert_select "html[lang=zh-CN] h1", text: "邮件广播"
    assert_select "label", text: "主题键"
    get workspace_broadcast_path(@workspace, @draft)
    assert_select "label", text: "邮件正文（Markdown）"
    assert_select ".recipient-review strong", text: "已记录许可"
    assert_select "a[href=?]", @path, text: "审批单 ##{@approval.id} · 待审批"
    assert_select "button", text: "提交审批"
    assert_no_difference [ "BroadcastApproval.count", "Delivery.count", "DeliveryAttempt.count" ] do
      post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
      assert_redirected_to @path
      follow_redirect!
      assert_select "html[lang=zh-CN] h1", text: "广播审批"
      assert_select ".approval-version [role=status]", text: "待审批"
      assert_select "button", text: "批准广播", count: 0
      assert_select "details code", text: digest
      @member.update!(role: "viewer", approver: true)
      get @path
      assert_select ".message-preview summary", text: "邮件预览"
      assert_select ".submitted-body", text: "Synthetic content"
      assert_select "button", text: "批准广播"
      post approve_workspace_broadcast_approval_path(@workspace, @draft, @approval), params: { authenticity_token: @token }
      follow_redirect!
      assert_select ".approval-version [role=status]", text: "已批准"
      assert_select "button", text: "撤回批准"
      assert_select "button", text: "安排发送", count: 0
      post eligibility_workspace_broadcast_approval_path(@workspace, @draft, @approval), params: { authenticity_token: @token }
      assert_select "p", text: "符合条件 1 人 · 已拦截 0 人"
      assert_select ".identity-row span", text: /已记录许可/
      assert_equal digest, @approval.reload.intent_digest
      assert_equal @member.user_id, @approval.decided_by_id
    end
  end

  test "Chinese draft errors describe invalid personalization, required content and superseded versions" do
    @member.user.update!(locale: "zh-CN")
    path = workspace_broadcast_path(@workspace, @draft)
    patch path, params: { broadcast: { subject: "{{ contact.private }}" }, authenticity_token: @token }
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /邮件标题.*contact.name/
    assert_equal "Studio notes", @draft.reload.subject
    @draft.update!(subject: "")
    post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
    follow_redirect!
    assert_select "[role=alert]", text: "请先保存邮件标题、正文和发件人，再提交审批。"
    get @path
    assert_select "[role=alert]", text: /较早的送审版本/
    assert_select "button", text: "批准广播", count: 0
  end

  test "Chinese submission keeps an empty rendered letter editable until it has visible text" do
    @member.user.update!(locale: "zh-CN")
    @draft.update!(email_format: "studio_letter", body_markdown: "[draft]: https://example.test/story")
    assert_no_difference [ "BroadcastApproval.count", "Delivery.count", "DeliveryAttempt.count" ] do
      post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
      assert_redirected_to workspace_broadcast_path(@workspace, @draft)
      follow_redirect!
      assert_select "[role=alert]", text: "纯文本邮件中没有正文。请在草稿中添加可见文字，再提交审批。"
    end
    assert_equal "draft", @draft.reload.status
    @draft.update!(body_markdown: "阅读[本期内容](https://example.test/story)")
    assert_difference "BroadcastApproval.count", 1 do
      post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
    end
    assert_redirected_to workspace_broadcast_approval_path(@workspace, @draft, @draft.broadcast_approvals.current.sole)
  end

  test "the permission page stops offering a broadcast once dispatch starts" do
    contact = @workspace.contacts.create!(email: "later@example.test")
    identity = contact.channel_identities.sole
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(topic: "updates", address_version: 1, granted_at: 1.day.ago,
      source: "Synthetic form", recorded_by: @member.user)
    permission_path = workspace_contact_identity_permission_path(@workspace, contact, identity)
    get permission_path
    assert_select "button", text: "Add to Review"
    @member.update!(approver: true)
    @draft.update!(scheduled_at: 2.hours.ago)
    approval = BroadcastApproval.submit!(@draft, @member.user)
    assert_equal :ok, approval.decide!(@member.user, "approved")
    schedule = Broadcasts::Schedule.new(approval)
    assert_equal :ok, schedule.register!(@member.user)
    schedule.start_if_due!(Time.current)
    assert_predicate @draft, :started?
    assert_no_difference([ "BroadcastRecipient.count", "Delivery.count", "DeliveryAttempt.count" ]) do
      get permission_path
      assert_response :success
      assert_select "button", text: "Add to Review", count: 0
    end
  end

  test "saving an unchanged schedule or an invalid subject preserves the active approval" do
    @draft.update!(body_markdown: "First\nSecond")
    approval, = ready_to_schedule(at: 2.hours.from_now.change(usec: 123456))
    assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@member.user)
    path = workspace_broadcast_path(@workspace, @draft)
    scheduled_at = @draft.reload.scheduled_at
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      get path
      assert_select "#schedule-edit-warning", text: /Saving changes invalidates the approval and cancels the schedule/
      assert_select "#schedule-edit-warning a[href=?]", workspace_broadcast_approval_path(@workspace, @draft, approval)
      assert_select "button[name=cancel_schedule][aria-describedby=schedule-edit-warning]", text: "Save changes and cancel schedule"
      button = css_select("button[name=cancel_schedule]").sole["value"]
      assert_equal approval.id.to_s, button
      assert_equal 123456, scheduled_at.usec
      submitted = { authenticity_token: @token, cancel_schedule: button }
      displayed = css_select("input[type=datetime-local]").sole["value"]
      patch path, params: submitted.merge(broadcast: { scheduled_at: displayed, body_markdown: "First\r\nSecond", subject: @draft.subject })
      assert_redirected_to path
      follow_redirect!
      assert_select "#schedule-edit-warning"
      refute_includes response.body, "schedule was cancelled"
      assert_equal scheduled_at, @draft.reload.scheduled_at
      assert_equal "First\nSecond", @draft.body_markdown

      patch path, params: submitted.merge(broadcast: { scheduled_at: "not-a-time" })
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: "Check the subject, body and UTC schedule."
      assert_select "#cancelled-schedule, #inactive-schedule", count: 0
      assert_equal scheduled_at, @draft.reload.scheduled_at

      patch path, params: submitted.merge(broadcast: { subject: "{{ contact.private }}" })
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: /contact.name/
      assert_select "#schedule-edit-warning"
      refute_includes response.body, "schedule was cancelled"
      assert_equal "Studio notes", @draft.reload.subject
      assert_equal "approved", approval.reload.status
      assert_equal "scheduled", @draft.status
    end
  end

  test "saving a scheduled edit only cancels the version on the button and requires fresh approval" do
    @member.user.update!(locale: "zh-CN")
    approval, = ready_to_schedule
    assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@member.user)
    @member.update!(approver: false)
    path = workspace_broadcast_path(@workspace, @draft)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      get path
      assert_select "#schedule-edit-warning", text: /保存更改会使审批失效并取消排期/
      assert_select "button[name=cancel_schedule]", text: "保存更改并取消排期"
      patch path, params: { authenticity_token: @token, cancel_schedule: approval.id, broadcast: { subject: "New subject" } }
      assert_redirected_to path
      follow_redirect!
      assert_select "#cancelled-schedule[role=status]", text: /原审批已失效，排期已取消。请重新提交审批，获批后重新安排发送/
      assert_select "#cancelled-schedule a[href=?]", workspace_broadcast_approval_path(@workspace, @draft, approval, anchor: "delivery-report")
      assert_select "#schedule-edit-warning, #inactive-schedule", count: 0
      assert_select "input[type=submit][value=?]", "保存草稿"
      assert_select "button", text: "提交审批"
      assert_equal "New subject", @draft.reload.subject
      assert_equal "superseded", approval.reload.status
      assert_equal "draft", @draft.status
      refute BroadcastApproval.due(1.day.from_now).exists?(id: approval.id)
      get path
      assert_select "#inactive-schedule[role=alert]", text: /批准已失效，原排期不会执行/
      assert_select "#cancelled-schedule", count: 0
      refute_includes response.body, "排期已取消"
    end
  end

  test "a stale editor cannot cancel a later schedule and a viewer cannot confirm the change" do
    approval, = ready_to_schedule
    path = workspace_broadcast_path(@workspace, @draft)
    get path
    assert_select "input[type=submit][value=?]", "Save draft details"
    assert_select "#schedule-edit-warning", count: 0
    assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@member.user)
    edit = { authenticity_token: @token, broadcast: { subject: "Edited in another tab" } }
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      [ edit, edit.merge(cancel_schedule: ""), edit.merge(cancel_schedule: @approval.id) ].each do |stale|
        patch path, params: stale
        assert_response :conflict
        assert_select "[role=alert]", text: /Your changes were not saved/
        assert_select "#schedule-edit-warning"
        assert_select "input[id=broadcast_subject][value=?]", "Edited in another tab"
        assert_select "button[name=cancel_schedule][value=?]", approval.id.to_s
        assert_equal "Studio notes", @draft.reload.subject
        assert_equal "approved", approval.reload.status
      end
      @member.update!(role: "viewer")
      get path
      assert_select "#schedule-edit-warning, button[name=cancel_schedule]", count: 0
      patch path, params: edit.merge(cancel_schedule: approval.id)
      assert_response :forbidden
      assert_equal "scheduled", @draft.reload.status
    end
  end

  test "a pause warns about stored schedules before and after registration" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    @member.update!(approver: true)
    @draft.update!(scheduled_at: 2.hours.from_now)
    approval = BroadcastApproval.submit!(@draft, @member.user)
    assert_equal :ok, approval.decide!(@member.user, "approved")
    path = workspace_broadcast_approval_path(@workspace, @draft, approval)
    get path
    assert_select "p.guide-warning", text: /Due broadcasts may start/
    assert_select "button", text: "Schedule broadcast"
    schedule = schedule_workspace_broadcast_approval_path(@workspace, @draft, approval)
    post schedule, params: { authenticity_token: @token }
    assert_response :ok
    assert_select "dialog[open] h1", text: "Confirm recipients"
    assert_select "dialog .guide-warning", text: /Due broadcasts may start/
    assert_select "dialog #schedule-counts p", text: "1 eligible · 0 blocked"
    assert_select "a[autofocus][href=?]", path, text: "Cancel"
    assert_select "button[name=confirm_all_contacts][value='1']", text: "Confirm schedule"
    assert_nil approval.reload.schedule_state
    post schedule, params: confirmation
    assert_redirected_to path
    follow_redirect!
    assert_select "p.guide-warning", text: /Due broadcasts may start/
    get workspace_guide_path(@workspace)
    assert_select "a[href=?]", path
    assert_equal :ok, approval.revoke!(@member.user)
    get workspace_guide_path(@workspace)
    assert_select "a[href=?]", path, count: 0
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "a direct post without a current review cannot schedule even if it claims confirmation" do
    approval, schedule = ready_to_schedule
    assert_no_difference %w[Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      post schedule, params: { authenticity_token: @token, confirm_all_contacts: "1", review_digest: "incorrect" }
      assert_response :conflict
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_select "dialog [role=alert]", text: /Review the current numbers/
      post schedule, params: confirmation.except(:confirm_all_contacts)
      assert_response :conflict
      post schedule, params: confirmation.merge(confirm_all_contacts: "true")
      assert_response :conflict
      refute_includes response.body, "reader@example.test"
      assert_nil approval.reload.schedule_state
    end
  end

  test "a swap in permission with equal totals needs another decision before writing suppressions" do
    @member.user.update!(locale: "zh-CN")
    first = @workspace.contacts.sole.channel_identities.sole
    second = @workspace.contacts.create!(email: "other@example.test").channel_identities.sole
    second.update!(subscribed: true)
    second.marketing_permissions.create!(topic: "updates", address_version: 1, granted_at: 1.day.ago,
      source: "Synthetic form", recorded_by: @member.user)
    @draft.add_recipient!(contact_id: second.contact_id, identity_id: second.id)
    approval, schedule = ready_to_schedule
    first.update!(subscribed: false)
    post schedule, params: { authenticity_token: @token }
    assert_response :ok
    assert_select "dialog h1", text: "确认收件范围"
    assert_select "#schedule-counts h2", text: "已审批名单 · 2 人"
    assert_select "#schedule-counts p", text: "符合条件 1 人 · 已拦截 1 人"
    assert_select "dialog button", text: "确认排期"
    previous = confirmation
    assert_empty Delivery.all
    first.update!(subscribed: true)
    second.update!(subscribed: false)
    post schedule, params: previous
    assert_response :conflict
    assert_select "dialog [role=alert]", text: /请重新核对当前人数/
    assert_select "#schedule-counts p", text: "符合条件 1 人 · 已拦截 1 人"
    refute_equal previous[:review_digest], confirmation[:review_digest]
    assert_nil approval.reload.schedule_state
    assert_empty Delivery.all
    current = confirmation
    2.times do
      post schedule, params: current
      assert_redirected_to workspace_broadcast_approval_path(@workspace, @draft, approval)
    end
    assert_equal "scheduled", approval.reload.schedule_state
    assert_equal second.id, Delivery.sole.channel_identity_id
    assert_equal "suppressed", Delivery.sole.status
    assert_empty DeliveryAttempt.all
  end

  test "a later opt-out refreshes the count and a revoked decision cannot be confirmed" do
    approval, schedule = ready_to_schedule
    post schedule, params: { authenticity_token: @token }
    original = confirmation
    identity = @workspace.contacts.sole.channel_identities.sole
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: @draft.topic)))
    post schedule, params: original
    assert_response :conflict
    assert_select "#schedule-counts p", text: "0 eligible · 1 blocked"
    current = confirmation
    assert_equal :ok, approval.revoke!(@member.user)
    post schedule, params: current
    assert_response :conflict
    assert_select "dialog", count: 0
    assert_nil approval.reload.schedule_state
    assert_empty Delivery.all
  end

  test "a reviewer who becomes a viewer cannot register after the count check" do
    approval, schedule = ready_to_schedule
    post schedule, params: { authenticity_token: @token }
    original = confirmation
    @member.update!(role: "viewer")
    post schedule, params: original
    assert_response :forbidden
    assert_nil approval.reload.schedule_state
    assert_empty Delivery.all
  end

  test "an approved segment needs its own confirmation against the frozen list" do
    @draft.update!(segment: @workspace.segments.create!(name: "Readers",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] }))
    approval, schedule = ready_to_schedule
    path = workspace_broadcast_approval_path(@workspace, @draft, approval)
    get path
    timestamp = approval.intent.fetch("scheduled_at_iso8601")
    assert_select "time[datetime=?]", timestamp, text: @draft.scheduled_at.utc.strftime("%F %T UTC")
    assert_select ".schedule-local[data-schedule-time-timestamp-value=?]", timestamp
    post schedule, params: { authenticity_token: @token }
    assert_response :ok
    assert_select ".schedule-source", text: /Review studio/
    assert_select "#schedule-scope", text: /Segment ##{@draft.segment_id}\./
    assert_select "#schedule-time time[datetime=?]", timestamp
    assert_select "button[name=confirm_segment][value='1']", text: "Confirm schedule"
    assert_select "[name=confirm_all_contacts], [name=confirm_elapsed]", count: 0
    post schedule, params: confirmation
    assert_response :conflict
    assert_nil approval.reload.schedule_state
    assert_empty Delivery.all
    accepted = confirmation.except(:confirm_all_contacts).merge(confirm_segment: "1")
    2.times do
      post schedule, params: accepted
      assert_redirected_to path
    end
    assert_equal "scheduled", approval.reload.schedule_state
  end

  test "crossing the approved instant requires a new warning and separate acknowledgement" do
    approval, schedule = ready_to_schedule(at: 1.minute.from_now.change(usec: 0))
    post schedule, params: { authenticity_token: @token }
    assert_select "[name=confirm_elapsed]", count: 0
    future = confirmation
    travel_to @draft.scheduled_at do
      assert_no_difference %w[Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
        post schedule, params: future.merge(confirm_elapsed: "1")
        assert_response :conflict
        assert_select "#schedule-time strong", text: "The approved time has arrived."
        assert_select "input[type=checkbox][name=confirm_elapsed][required]:not([checked])"
        refute_equal future[:review_digest], confirmation[:review_digest]
        post schedule, params: confirmation
        assert_response :conflict
        assert_nil approval.reload.schedule_state
        post schedule, params: confirmation.merge(confirm_elapsed: "1")
        assert_redirected_to workspace_broadcast_approval_path(@workspace, @draft, approval)
        assert_equal "scheduled", approval.reload.schedule_state
      end
    end
  end

  test "returning to a workspace, changing membership or waiting out the review requires confirmation again" do
    other = Workspace.create!(name: "Second studio")
    other.memberships.create!(user: @member.user, role: "editor")
    approval, schedule = ready_to_schedule
    post schedule, params: { authenticity_token: @token }
    original = confirmation
    post select_workspace_path(other), params: { authenticity_token: @token }
    post schedule, params: original
    assert_response :not_found
    post select_workspace_path(@workspace), params: { authenticity_token: @token }
    post schedule, params: original
    assert_response :conflict
    before_change = confirmation
    @member.update!(role: "admin")
    post schedule, params: before_change
    assert_response :conflict
    current = confirmation
    travel 6.minutes do
      post schedule, params: current
      assert_response :conflict
      assert_nil approval.reload.schedule_state
      assert_empty Delivery.all
    end
  end

  test "manual preview pages only eligible selections in contact order and identifies off-page samples" do
    @draft.update!(body_markdown: "{{ contact.email }}")
    sample = preview_reader("example", selected: false)
    early = @workspace.contacts.create!(email: "primary@example.test")
    later = 7.times.map { |index| preview_reader("later-#{index}") }
    alternate = early.build_identity(channel_type: "email", address: "selected@example.test")
    early.save!
    permit_preview(alternate, selected: true)
    path = workspace_broadcast_preview_path(@workspace, @draft)
    assert_no_difference %w[BroadcastRecipient.count BroadcastApproval.count Delivery.count DeliveryAttempt.count] do
      get path, params: { identity_id: later.last.id }
      assert_response :success
      assert_includes response.headers["Cache-Control"], "no-store"
      choices = css_select(".identity-choice span").map(&:text)
      assert_equal [ "reader@example.test", alternate.address, *later.first(6).map(&:address) ], choices
      assert_select "#preview-scope", text: /Currently eligible/
      assert_select ".mail-body", text: later.last.address
      refute_includes response.body, sample.address
      get css_select("aside a").find { |link| link.text == "More identities" }["href"]
      assert_select ".identity-choice span", count: 1, text: later.last.address
      assert_select ".identity-choice[aria-current=true] span", text: later.last.address
      get css_select("aside a").find { |link| link.text == "Workspace addresses" }["href"]
      assert_select ".identity-choice span", text: sample.address
      get path, params: { identity_id: sample.id }
      assert_select "#preview-scope", text: /Sample only/
      assert_select ".mail-body", text: sample.address
    end
  end

  test "segment preview skips outsiders and blocked addresses and labels the empty fallback" do
    @member.user.update!(locale: "zh-CN")
    @workspace.contacts.sole.update!(locale: "zh-CN")
    reader = preview_reader("matching", selected: false)
    blocked = @workspace.contacts.create!(email: "blocked@example.test")
    @draft.update!(segment: @workspace.segments.create!(name: "English",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] }))
    path = workspace_broadcast_preview_path(@workspace, @draft)
    get path
    assert_select "html[lang=zh-CN] aside h2", text: "本次广播受众"
    assert_equal [ reader.address ], css_select(".identity-choice span").map(&:text)
    refute_includes response.body, blocked.email
    assert_raises(Broadcast::InvalidRecipient) { Broadcasts::Audience.new(@draft).snapshot }
    reader.update!(subscribed: false)
    get path
    assert_select "aside h2", text: "工作区邮箱"
    assert_select "#preview-scope", text: /仅作示例/
    assert_select ".identity-choice", count: 3
    assert_raises(Broadcast::InvalidRecipient) { Broadcasts::Audience.new(@draft).snapshot }
  end

  test "personalized subject errors link the second reader without copying their details into the alert" do
    bad = preview_reader("second")
    bad.contact.update!(name: "Private\tName")
    @draft.update!(subject: "Hi {{ contact.name }}")
    path = workspace_contact_path(@workspace, bad.contact_id)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count] do
      get workspace_broadcast_preview_path(@workspace, @draft, identity_id: bad.id)
      assert_response :unprocessable_content
      assert_select "article [role=alert] a[href=?]", path, text: "Check contact ##{bad.contact_id}"
      @member.user.update!(locale: "zh-CN")
      post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
      assert_redirected_to workspace_broadcast_path(@workspace, @draft)
      follow_redirect!
      assert_select "#subject-error[role=alert] a[href=?]", path, text: "核对联系人 ##{bad.contact_id}"
      refute_match(/Private|example\.test/, css_select("#subject-error").sole.text)
      get path
      assert_response :success
      post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
      @member.update!(role: "viewer")
      follow_redirect!
      assert_select "#subject-error", count: 0
    end
  end

  test "a control character in a fixed subject never blames a contact used only in the body" do
    @draft.update!(subject: "Fixed\tTitle", body_markdown: "Hi {{ contact.name }}")
    post workspace_broadcast_approvals_path(@workspace, @draft), params: { authenticity_token: @token }
    follow_redirect!
    assert_select "[role=alert]", text: /control characters/
    assert_select "#subject-error", count: 0
  end

  test "preview renders the specific workspace identity as escaped text without changing delivery or audience" do
    contact = @workspace.contacts.sole
    alternate = contact.build_identity(channel_type: "email", address: "alternate@example.test")
    contact.save!
    @draft.update!(subject: "Hi {{ contact.name }}", body_markdown: "<b>{{ contact.email }}</b>")
    preview = workspace_broadcast_preview_path(@workspace, @draft)
    assert_no_difference [ "Delivery.count", "BroadcastRecipient.count", "BroadcastApproval.count" ] do
      get preview, params: { identity_id: alternate.id }
      assert_response :success
      assert_select ".mail-body", text: "<b>alternate@example.test</b>"
      assert_select ".mail-body b", count: 0
    end
    other = Workspace.create!(name: "Other")
    outsider = other.contacts.build(name: "Other reader")
    identity = outsider.build_identity(channel_type: "email", address: "other@example.test")
    outsider.save!
    get preview, params: { identity_id: identity.id }
    assert_response :not_found
    contact.update!(name: nil)
    get preview, params: { identity_id: alternate.id }
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /contact.name/
  end

  test "studio letter previews both parts for the selected identity and binds the template to approval" do
    reader = @workspace.contacts.sole
    reader.update!(name: "Birch **Studio**")
    alternate = reader.build_identity(channel_type: "email", address: "alternate@example.test")
    reader.save!
    body = "## Hello {{ contact.name }}\n\n**Inbox**: {{ contact.email }}\n\n[Programme](https://example.test/schedule)"
    patch workspace_broadcast_path(@workspace, @draft), params: {
      broadcast: { email_format: "studio_letter", body_markdown: body }, authenticity_token: @token
    }
    assert_response :see_other
    assert_equal "studio_letter", @draft.reload.email_format
    assert_equal "superseded", @approval.reload.status
    preview = workspace_broadcast_preview_path(@workspace, @draft)
    assert_no_difference [ "Delivery.count", "BroadcastRecipient.count", "BroadcastApproval.count" ] do
      get preview, params: { identity_id: alternate.id }
      assert_response :success
      frame = css_select("iframe[sandbox]").sole
      assert_equal "", frame["sandbox"]
      letter = Nokogiri::HTML5(frame["srcdoc"])
      assert_equal "Hello Birch **Studio**", letter.at_css("h2").text.strip
      assert_match(/font-size:/, letter.at_css("h2")["style"])
      assert_equal [ "Inbox" ], letter.css("strong").map { |node| node.text.strip }
      assert_equal "https://example.test/schedule", letter.at_css("a")["href"]
      assert_includes letter.text, alternate.address
      get preview, params: { identity_id: alternate.id, part: "text" }
      assert_response :success
      assert_select "iframe", count: 0
      assert_select ".mail-body", text: /Inbox: alternate@example.test/
    end
    approval = BroadcastApproval.submit!(@draft, @approval.submitted_by)
    assert_equal "studio_letter", approval.intent.fetch("template_id")
    assert_match(/\A[0-9a-f]{64}\z/, approval.intent.fetch("template_revision_digest"))
    @draft.update!(email_format: "plain_text")
    assert_equal "superseded", approval.reload.status
  end

  test "a paused preview preserves the selected reader and declines a stale copy request" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    identity = @workspace.contacts.sole.channel_identities.sole
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count" ] do
      post test_email_workspace_broadcast_preview_path(@workspace, @draft),
        params: { authenticity_token: @token, identity_id: identity.id, part: "text" }
      assert_redirected_to workspace_broadcast_preview_path(@workspace, @draft, identity_id: identity.id, part: "text")
      follow_redirect!
      assert_select ".test-copy button", count: 0
      assert_select ".test-copy p", text: /Test emails are unavailable/
      assert_select "[role=status]", text: /No test email was sent/
    end
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "an editor can review a test before the first contact and see why a draft cannot be sent" do
    workspace = Workspace.create!(name: "Empty")
    workspace.memberships.create!(user: @member.user, role: "editor")
    draft = workspace.broadcasts.create!(name: "First issue", topic: "updates", channel_type: "email",
      subject: "Hi {{ contact.name }}", body_markdown: "{{ contact.email }}")
    post "/workspaces/#{workspace.id}/select", params: { authenticity_token: @token }
    assert_response :see_other
    assert_no_difference [ "Contact.count", "ChannelIdentity.count", "Delivery.count", "BroadcastApproval.count" ] do
      get workspace_broadcast_preview_path(workspace, draft)
      assert_select "h2", text: "No email identities yet"
      get css_select(".test-copy a").sole["href"]
      assert_select "article h2", text: "[Test] Hi Test reader"
      assert_select ".mail-body", text: @member.user.email_address
      assert_select ".test-copy p", text: /Save a sender/
      assert_select ".test-copy button", count: 0
      draft.update!(channel_account: workspace.configure_ses!(region: "eu-west-1", from_address: "sender@example.test",
        access_key_id: SecureRandom.hex(16), secret_access_key: SecureRandom.hex(16)))
      get workspace_broadcast_preview_path(workspace, draft, copy: "test")
      assert_select ".test-copy button", text: "Send test to me"
    end
  end

  test "viewer and cross-workspace requests cannot send test copies" do
    @member.update!(role: "viewer")
    get workspace_broadcast_preview_path(@workspace, @draft)
    assert_response :success
    assert_select ".test-copy", count: 0
    get workspace_broadcast_preview_path(@workspace, @draft, copy: "test")
    assert_response :forbidden
    post test_email_workspace_broadcast_preview_path(@workspace, @draft), params: { authenticity_token: @token }
    assert_response :forbidden
    other = Workspace.create!(name: "Other workspace")
    post test_email_workspace_broadcast_preview_path(other, @draft), params: { authenticity_token: @token }
    assert_response :not_found
    assert_empty Delivery.all
  end

  test "only an explicitly authorized member can approve the reviewed request" do
    assert_select "details[open]", text: /Synthetic content/
    attempt = approve_workspace_broadcast_approval_path(@workspace, @draft, @approval)
    post attempt, params: { authenticity_token: @token, approver: true }
    assert_response :forbidden
    assert_equal "pending", @approval.reload.status
    other = Workspace.create!(name: "Other")
    get workspace_broadcast_approval_path(other, @draft, @approval)
    assert_response :not_found
    @member.update!(approver: true)
    post attempt, params: { authenticity_token: @token }
    assert_redirected_to @path
    assert_equal "approved", @approval.reload.status
    @draft.update!(subject: "Revised")
    post attempt, params: { authenticity_token: @token }
    assert_response :conflict
    assert_equal "superseded", @approval.reload.status
  end

  test "pending preview renders an eligible frozen identity only for an approver and detects stale input" do
    @draft.update!(subject: "Hi {{ contact.name }}", body_markdown: "## Dear {{ contact.name }}\n\nVersion A for {{ contact.email }}",
      email_format: "studio_letter")
    approval = BroadcastApproval.submit!(@draft, @approval.submitted_by)
    path = workspace_broadcast_approval_path(@workspace, @draft, approval)
    get path
    assert_select ".message-preview summary", text: "Submitted source"
    refute_includes response.body, "reader@example.test"
    @member.update!(approver: true)
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "BroadcastApproval.count" ] do
      get path
      assert_response :success
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_select ".message-preview[open] h2", text: "Hi Example reader"
      assert_select ".submitted-body", text: /Version A for reader@example.test/
      assert_select ".submitted-body", text: /\{\{|## Dear/, count: 0
      assert_select ".message-source:not([open]) p", text: /## Dear \{\{ contact.name \}\}/
      assert_select ".message-preview iframe, .message-preview img, .message-preview a", count: 0
      assert_select "button", text: "Approve broadcast"
    end
    assert_equal "pending", approval.reload.status
    @workspace.contacts.sole.update!(name: "New name")
    get path
    assert_select "[role=alert]", text: /earlier submission/
    assert_select "button", text: "Approve broadcast", count: 0
    refute_includes response.body, "New name"
    assert_equal "pending", approval.reload.status
    post approve_workspace_broadcast_approval_path(@workspace, @draft, approval), params: { authenticity_token: @token }
    assert_response :conflict
    assert_equal "superseded", approval.reload.status
    get path
    assert_select ".message-preview summary", text: "Submitted source"
    assert_select "[role=alert]", text: /earlier submission/
    refute_includes response.body, "reader@example.test"
  end

  test "a withdrawn address never supplies personalization for a preview" do
    @member.update!(approver: true)
    @draft.update!(body_markdown: "For {{ contact.email }}")
    approval = BroadcastApproval.submit!(@draft, @approval.submitted_by)
    identity = @workspace.contacts.sole.channel_identities.sole
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: @draft.topic)))
    get workspace_broadcast_approval_path(@workspace, @draft, approval)
    assert_response :success
    assert_select ".message-preview summary", text: "Submitted source"
    refute_includes response.body, identity.address
    assert_equal "pending", approval.reload.status
  end

  private

  def preview_reader(name, selected: true)
    contact = @workspace.contacts.create!(email: "#{name}@example.test", name: name, locale: "en")
    contact.channel_identities.sole.tap { |identity| permit_preview(identity, selected: selected) }
  end

  def permit_preview(identity, selected:)
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(topic: "updates", address_version: identity.address_version, granted_at: 1.day.ago,
      source: "Synthetic form", recorded_by: @member.user)
    @draft.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id) if selected
  end

  def ready_to_schedule(at: 2.hours.from_now)
    @member.update!(approver: true)
    @draft.update!(scheduled_at: at)
    approval = BroadcastApproval.submit!(@draft, @member.user)
    assert_equal :ok, approval.decide!(@member.user, "approved")
    [ approval, schedule_workspace_broadcast_approval_path(@workspace, @draft, approval) ]
  end

  def confirmation
    digest = css_select('input[name="review_digest"]').sole["value"]
    TestLogAudit.watch(:schedule_review, digest)
    { authenticity_token: @token, confirm_all_contacts: "1", review_digest: digest }
  end
end
