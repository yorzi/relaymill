require_relative "../config/environment"
require "rails/test_help"
require_relative "support/held_broadcasts"
require_relative "support/sequence_fixture"

class WorkspaceSwitchTest < ActionDispatch::IntegrationTest
  include SequenceFixture

  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "switch-#{SecureRandom.hex(8)}"
    @marketing = Rails.application.config.x.ses_marketing
    @user = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(16))
    @home = Workspace.create!(name: "Current studio")
    @source = @home.memberships.create!(user: @user, role: "admin", approver: true)
    @target = Workspace.create!(name: "<Other studio>")
    @member = @target.memberships.create!(user: @user, role: "viewer")
    @guide = workspace_guide_path(@target)
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
    Rails.application.config.x.ses_marketing = @marketing
  end

  test "a signed out report link requires a separate switch without approving or sending" do
    approval = HeldBroadcasts.seed(@target, @user).sole
    path = workspace_broadcast_approval_path(@target, approval.broadcast_id, approval, results: "unconfirmed", after: 0)
    get path
    assert_redirected_to new_session_path
    login
    assert_redirected_to path
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      values = confirmation(path)
      assert_select "html[lang=en] h1", text: "Switch workspaces to open this link?"
      assert_select "main strong bdi", text: @home.name
      assert_select "main strong bdi", text: @target.name
      assert_select "main a[href=?]", root_path, text: "Stay in the current workspace"
      assert_select "main form", count: 1
      refute_match(/Private issue|Private subject|Private reader|example\.test|Private content/, response.body)
      get root_path
      assert_select "h1", text: @home.name
      post revoke_workspace_broadcast_approval_path(@target, approval.broadcast_id, approval), params: { authenticity_token: csrf }
      assert_response :not_found
      post workspace_switch_path, params: values
      assert_response :see_other
      assert_redirected_to path
      follow_redirect!
      assert_select ".approval-review"
      assert_select "form[action=?]", revoke_workspace_broadcast_approval_path(@target, approval.broadcast_id, approval), count: 0
      post workspace_switch_path, params: values
      assert_response :not_found
      get root_path
      assert_select "h1", text: @target.name
    end
    assert_equal "approved", approval.reload.status
  end

  test "an acceptance link keeps its recipient filter after login and an explicit workspace switch" do
    approval = HeldBroadcasts.seed(@target, @user).sole
    delivery = approval.delivery_rows.order(:id).last
    delivery.delivery_attempt.record_response!("provider_accepted", "accepted-1")
    path = workspace_broadcast_approval_path(@target, approval.broadcast_id, approval, results: "accepted", after: 0)
    get path
    assert_redirected_to new_session_path
    login
    assert_redirected_to path
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      values = confirmation(path)
      refute_match(/Private issue|Private subject|Private reader|example\.test|Private content/, response.body)
      post workspace_switch_path, params: values
      assert_redirected_to path
      follow_redirect!
      assert_select "#delivery-report details[open] article", count: 1
      assert_select "#delivery-report article h3", text: "Contact ##{delivery.contact_id} · Accepted by SES"
      assert_select "#delivery-report .report-refresh a[href*='results=accepted']"
    end
  end

  test "attempt numbers stay within one request after login and an explicit switch" do
    current = HeldBroadcasts.seed(@home, @user).sole
    target, other = HeldBroadcasts.seed(@target, @user, count: 2)
    number = target.delivery_rows.order(:id).last.delivery_attempt.id
    base = workspace_broadcast_approval_path(@target, target.broadcast_id, target)
    path = "#{base}?attempt=#{number}"
    get path
    login
    assert_redirected_to path
    get path, headers: { "X-RelayMill-Report" => "refresh" }
    assert_response :not_found
    post workspace_switch_path, params: confirmation(path)
    assert_redirected_to path
    follow_redirect!
    assert_select ".attempt-history mark", text: "Attempt ##{number}"
    assert_select "form[method=get][action=?] input[name=attempt][value=?]", "#{base}#delivery-report", number.to_s
    [ current, other ].each do |foreign|
      get base, params: { attempt: foreign.delivery_rows.order(:id).last.delivery_attempt.id }
      assert_select "#delivery-report article, .retry-delivery", count: 0
      assert_select "#delivery-report p", text: /No matching attempt.*Do not resend/
    end
    [ "", "0", "1e2", 2**63, "1&attempt=2", "1&results=failed", "1&after=0" ].each do |invalid|
      get "#{base}?attempt=#{invalid}", headers: { "X-RelayMill-Report" => "refresh" }
      assert_response :bad_request
    end
  end

  test "guide and history links keep bounded filters and only the latest confirmation is valid" do
    @user.update!(locale: "zh-CN")
    login
    first = workspace_guide_path(@target, locale: "en", before: 4, deliveries_before: 8, steps_before: 10)
    second = workspace_reviews_path(@target, view: "history", inactive: "1", before: 17)
    stale = confirmation(first)
    assert_select "html[lang=zh-CN] h1", text: "切换工作区并打开链接？"
    assert_select "input[type=submit][value=?]", "切换并打开"
    current = confirmation(second)
    post workspace_switch_path, params: stale
    assert_response :not_found
    post workspace_switch_path, params: current
    assert_redirected_to second
    follow_redirect!
    assert_select "#inactive-filter"
    post select_workspace_path(@home), params: { authenticity_token: csrf }
    post workspace_switch_path, params: confirmation(first)
    assert_redirected_to first
    follow_redirect!
    assert_select "html[lang=en] .workspace-guide"
    assert_equal "zh-CN", @user.reload.locale
  end

  test "a sequence link cannot drift to a newer version or another parent" do
    @member.update!(role: "admin", approver: true)
    setup_audience(@target, @user)
    series = @target.sequences.create!(name: "Welcome")
    first = SequenceVersion.submit!(series, @user, attributes: @fields, steps: @steps)
    path = review_workspace_sequence_path(@target, series, first, before: 6)
    login
    get workspace_sequence_path(@target, series)
    assert_response :not_found
    get review_workspace_sequence_path(@target, @target.sequences.create!(name: "Other"), first)
    assert_response :not_found
    values = confirmation(path)
    refute_match(/Welcome|Your field guide/, response.body)
    latest = SequenceVersion.submit!(series, @user, attributes: @fields, steps: @steps, replaces: first.id)
    post workspace_switch_path, params: values
    assert_redirected_to path
    follow_redirect!
    assert_select ".approval-version [role=status]", text: /v1 .*Superseded/
    assert_equal "pending", latest.reload.status
  end

  test "foreign, invalid, non-page and unlisted requests have no confirmation or workspace details" do
    login
    outsider = Workspace.create!(name: "Other tenant")
    approval = HeldBroadcasts.seed(@home, @user).sole
    [ workspace_guide_path(outsider), workspace_mcp_tokens_path(@target), workspace_ses_channel_path(@target),
      workspace_broadcast_approval_path(@target, approval.broadcast_id, approval), workspace_guide_path("#{@target.id}x"),
      workspace_reviews_path(@target, view: "pending", inactive: 1), "#{@guide}.json", "#{@guide}?before[]=1",
      "#{@guide}?before=0", "#{@guide}?before=9223372036854775808", "#{@guide}?locale=en&locale=en",
      "#{@guide}?return_to=//example.test" ].each do |path|
      get path
      assert_response :not_found
      assert_empty response.body
    end
    [ { "Accept" => "application/json" }, { "Accept" => "text/vnd.turbo-stream.html" }, { "X-RelayMill-Report" => "refresh" },
      { "Turbo-Frame" => "report" }, { "X-Sec-Purpose" => "prefetch" } ].each do |headers|
      get @guide, headers: headers
      assert_response :not_found
    end
    head @guide
    assert_response :not_found
  end

  test "a malformed link cannot be turned into a valid one by signing in" do
    get @guide, params: { locale: "other", return_to: "//example.test" }
    assert_redirected_to new_session_path
    login
    assert_redirected_to root_path
  end

  test "switch confirmation requires a form and CSRF and cannot override the destination" do
    login
    values = confirmation(@guide)
    post workspace_switch_path, params: values.except(:authenticity_token)
    assert_response :unprocessable_content
    post workspace_switch_path, params: values.merge(workspace_id: @home.id, return_to: "//example.test")
    assert_response :not_found
    post workspace_switch_path, params: values, as: :json
    assert_response :not_found
    post workspace_switch_path, params: values.merge(switch_token: "other")
    assert_response :not_found
    get root_path
    assert_select "h1", text: @home.name
  end

  test "expired, manually replaced and old login confirmations cannot switch a workspace" do
    login
    values = confirmation(@guide)
    travel 6.minutes do
      post workspace_switch_path, params: values
      assert_response :not_found
    end
    values = confirmation(@guide)
    [ @target, @home ].each do |workspace|
      post select_workspace_path(workspace), params: { authenticity_token: values[:authenticity_token] }
      assert_redirected_to root_path
    end
    post workspace_switch_path, params: values
    assert_response :not_found
    values = confirmation(@guide)
    delete session_path, params: { authenticity_token: values[:authenticity_token] }
    login
    get root_path
    post workspace_switch_path, params: values.merge(authenticity_token: csrf)
    assert_response :not_found
  end

  test "a removed request cannot be replaced by another approval for the same broadcast" do
    draft = @target.broadcasts.create!(name: "Private draft", channel_type: "email", topic: "news")
    request = draft.broadcast_approvals.create!(status: "pending", submitted_by: @user,
      intent: { body_markdown: "private body" }, intent_digest: SecureRandom.hex(32),
      snapshot: [ [ "target" ] ], sender: { name: "sender" })
    login
    values = confirmation(workspace_broadcast_approval_path(@target, draft, request))
    replacement = request.dup
    request.destroy!
    replacement.save!
    post workspace_switch_path, params: values
    assert_response :not_found
    get root_path
    assert_select "h1", text: @home.name
  end

  test "the original and target memberships must still be available on confirmation" do
    login
    values = confirmation(@guide)
    @member.destroy!
    @target.memberships.create!(user: @user, role: "viewer")
    post workspace_switch_path, params: values
    assert_response :not_found
    values = confirmation(@guide)
    @source.destroy!
    post workspace_switch_path, params: values
    assert_response :not_found
    get @guide
    assert_response :not_found
  end

  private

  def login
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: @user.password, authenticity_token: csrf }
    assert_response :see_other
  end

  def csrf
    css_select('meta[name="csrf-token"]').sole["content"]
  end

  def confirmation(path)
    get path
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "form[action=?][method=post]", workspace_switch_path
    { switch_token: css_select("input[name=switch_token]").sole["value"], authenticity_token: csrf }
  end
end
