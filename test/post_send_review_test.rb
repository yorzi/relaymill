require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/model_dns"
require_relative "support/review_history"

class PostSendReviewTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false
  include WebMock::API
  include ReviewHistory

  OPENAI = "https://api.openai.com/v1/chat/completions"
  ANTHROPIC = "https://api.anthropic.com/v1/messages"

  setup do
    @cache_prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "review-check-#{SecureRandom.hex(6)}"
    @workspace = Workspace.create!(name: "Private workspace")
    password = SecureRandom.hex(16)
    @user = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: password)
    @member = @workspace.memberships.create!(user: @user, role: "editor")
    seed_history(@workspace, @user)
    @path = workspace_broadcast_post_send_review_path(@workspace, @issue)
    @summary = workspace_broadcast_path(@workspace, @issue)
    @key = SecureRandom.hex(20)
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: password, authenticity_token: csrf }
    assert_response :redirect
  end

  teardown do
    Rack::Attack.cache.prefix = @cache_prefix
    [ @workspace, @other ].compact.each do |workspace|
      attempts = DeliveryAttempt.where(delivery_id: Delivery.where(workspace_id: workspace.id).select(:id))
      DeliveryReceipt.where(delivery_attempt_id: attempts.select(:id)).delete_all
      attempts.delete_all
      Delivery.where(workspace_id: workspace.id).delete_all
      BroadcastApproval.where(broadcast_id: workspace.broadcasts.select(:id)).delete_all
      workspace.destroy!
    end
    @user.destroy!
  end

  test "pool comparable denominators and show unsupported fields as missing without a model" do
    review = load_review
    assert_equal [ "Workshop notes", "Spring dates", "January dispatch" ], review.history.map { |r| r.broadcast.name }
    assert_equal({ "attempted" => 7, "provider_accepted" => 5, "delivered" => 2, "bounced" => 1,
      "complained" => 1, "unsubscribed" => 1, "failed" => 1, "unknown" => 1, "suppressed" => 1,
      "opened_human" => 1, "clicked_human" => 1, "opened_raw" => 1, "opened_automated" => 1,
      "clicked_raw" => 2, "clicked_automated" => 1 }, review.current.counts)
    assert_equal [ nil, nil, nil, nil ], review.history.first.counts.values_at("delivered", "bounced", "complained", "clicked_raw")
    assert_equal 0, review.history.second.counts["opened_human"]
    assert_equal [ 28.6, 71.4, 2, -42.9, 5, 7 ], review.comparison("delivered").deconstruct
    assert_equal [ 50.0, nil, 0, nil, 0, 0 ], review.comparison("clicked_automated").deconstruct
    assert_equal [ 71.4, 88.9, 3, -17.5, 8, 9 ], review.comparison("provider_accepted").deconstruct
    get @summary
    assert_select "a[href=?]", @path
    get @path
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "tr[data-metric=delivered] td", text: /71.4%/
    assert_select "details", count: 3
    assert_select "button:not([aria-controls=workspace-menu])", count: 0
    assert_includes response.body, "Local comparison available"
    assert_not_requested :post, OPENAI
  end

  test "preparation failures stay visible but outside current and pooled attempt rates" do
    archive(@workspace, @user, "Earlier", 60.days.ago, %w[failed delivered preparation_failed])
    unsent = archive(@workspace, @user, "No attempts", 55.days.ago, %w[preparation_failed])
    current = archive(@workspace, @user, "Current", 50.days.ago, %w[provider_accepted preparation_failed preparation_failed])

    review = Broadcasts::PostSendReview.load(@member, current.id)
    assert_equal [ 0.0, 50.0, 1, -50.0, 1, 2 ], review.comparison("failed").deconstruct
    assert_equal 2, review.current.failed_before_attempt
    assert_equal 1, review.history.sole.failed_before_attempt
    assert_equal 0, review.aggregates[:current].fetch("failed")
    assert_equal 1, review.aggregates[:previous].sole.fetch("failed")
    assert_not_includes review.aggregates[:current].keys, "failed_before_attempt"
    assert_raises(Broadcasts::PostSendReview::Unavailable) { Broadcasts::PostSendReview.load(@member, unsent.id) }

    path = workspace_broadcast_post_send_review_path(@workspace, current)
    get path
    assert_response :success
    assert_select "tr[data-metric=failed] td", text: /0\.0%.*0 \/ 1/
    assert_select "tr[data-metric=failed] td", text: /50\.0%.*1 \/ 2/
    assert_select "section[aria-labelledby=outcomes] p", text: /Failed before an attempt.*2/
    assert_select "details p", text: /Failed before an attempt.*1/

    @user.update!(locale: "zh-CN")
    get path
    assert_select "section[aria-labelledby=outcomes] p", text: /尝试前失败 2/
    assert_select "details p", text: /尝试前失败 1/
    # The operational report must still list the two records that need attention.
    report = Broadcasts::DeliveryReport.new(current.broadcast_approvals.sole, filter: "failed")
    assert_equal 2, report.current.fetch("failed")
    assert_equal 2, report.rows.size
    assert report.rows.all? { |row| row.delivery_attempts.empty? }
  end

  test "newest five by first attempt exclude pending, later campaigns and other workspaces" do
    5.times { |i| archive(@workspace, @user, "Earlier #{i}", (i + 2).days.ago, %w[delivered]) }
    later = archive(@workspace, @user, "Later", 4.hours.ago, %w[delivered])
    pending = archive(@workspace, @user, "In flight", 36.hours.ago, %w[unknown claiming])
    assert_equal later.id, Broadcasts::PostSendReview.latest_broadcast_id(@workspace)
    @other = Workspace.create!(name: "Other studio")
    other = @other.broadcasts.create!(name: "Outside", topic: "notes", channel_type: "email")
    assert_equal 5.times.map { |i| "Earlier #{i}" }, load_review.history.map { |r| r.broadcast.name }
    assert_raises(Broadcasts::PostSendReview::Unavailable) { Broadcasts::PostSendReview.load(@member, pending.id) }
    get workspace_broadcast_post_send_review_path(@workspace, other)
    assert_response :not_found
    get workspace_broadcast_post_send_review_path(@other, @issue)
    assert_response :not_found
  end

  test "a late receipt can commit while the report keeps the same counts and filtered page" do
    path = workspace_broadcast_approval_path(@workspace, @issue, @issue.broadcast_approvals.sole, results: "delivered")
    refresh = -> { get path, headers: { "X-RelayMill-Report" => "refresh" } }
    during_receipt_commit(@issue, &refresh)
    assert_response :success
    assert_select "#delivery-report span", text: I18n.t("delivery.delivered", total: 2)
    assert_select "#delivery-report article", count: 2

    refresh.call
    assert_response :success
    assert_select "#delivery-report span", text: I18n.t("delivery.delivered", total: 3)
    assert_select "#delivery-report article", count: 3
  end

  test "a late receipt can commit without mixing current and earlier broadcasts in one review" do
    during_receipt_commit(@issue, @older) { get @path }
    assert_response :success
    assert_select "tr[data-metric=delivered] td:first-of-type small", text: /2 \/ 7/
    assert_select "tr[data-metric=delivered] td:nth-of-type(2) small", text: /5 \/ 7/

    get @path
    assert_response :success
    assert_select "tr[data-metric=delivered] td:first-of-type small", text: /3 \/ 7/
    assert_select "tr[data-metric=delivered] td:nth-of-type(2) small", text: /6 \/ 7/
  end

  test "a later retry stays with its original campaign and only adds one acceptance" do
    failed = @older.deliveries.find_by!(status: "failed")
    first = failed.delivery_attempt
    failed.delivery_attempts.create!(reference: SecureRandom.uuid, address_digest: first.address_digest,
      topic_arn: first.topic_arn, retry_of_id: first.id, authorized_by_id: @user.id,
      started_at: 1.minute.ago, responded_at: Time.current, outcome: "provider_accepted")
    failed.update!(status: "provider_accepted")
    assert_equal [ 3, 3, 0 ], load_review.history.last.counts.values_at("attempted", "provider_accepted", "failed")
  end

  test "both model presets get only aggregates and a successful redirect cannot reinvoke the model" do
    %w[openai anthropic].each do |provider|
      configure(provider)
      get @summary
      assert_includes response.body, LlmSetting::PROVIDERS.fetch(provider)
      assert_includes response.body, "Provider charges may apply"
      url = provider == "openai" ? OPENAI : ANTHROPIC
      captured = nil
      request = stub_request(:post, url).to_return do |outbound|
        captured = JSON.parse(outbound.body)
        response_for(provider, %w[hold_uncertain audit_consent].to_json)
      end
      assert_no_difference [ "DeliveryAttempt.count", "Broadcast.count", "DraftProposal.count", "DeliveryReceipt.count" ] do
        post @path, params: form
        assert_response :see_other
        follow_redirect!
      end
      assert_select "#advice", text: "AI priorities"
      assert_includes response.body, "Match uncertain submissions"
      assert_includes response.body, "Keep affected addresses suppressed"
      assert_not_includes response.body, @key
      assert_equal %w[max_tokens messages model], captured.except("system").keys.sort
      payload = JSON.parse(captured.fetch("messages").last.fetch("content"))
      assert_equal load_review.aggregates.as_json, payload.except("options")
      refute_match(/Private|Studio newsletter|internal|@example|private-path|synthetic-marketing|#{@key}/, captured.to_json)
      get @path
      assert_select "#advice", count: 0
      assert_requested request, times: 1
    end
  end

  test "changed history, insufficient history, model switch, pause and demotion never invoke a model" do
    configure("openai")
    get @summary
    previous = form
    archive(@workspace, @user, "Additional", 4.days.ago, %w[failed])
    post @path, params: previous
    assert_response :see_other
    get @path
    previous = form
    configure("anthropic")
    post @path, params: previous
    assert_response :see_other
    get workspace_broadcast_post_send_review_path(@workspace, @older)
    assert_includes response.body, "AI review needs three"
    assert_select "button:not([aria-controls=workspace-menu])", count: 0
    get @path
    current = form
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    begin
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      post @path, params: current
      follow_redirect!
      assert_includes response.body, "AI review is paused"
    ensure
      ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
    end
    @member.update!(role: "viewer")
    post @path, params: current
    assert_response :forbidden
    get @path
    assert_select "button:not([aria-controls=workspace-menu])", count: 0
    refute_includes response.body, "Anthropic"
    assert_not_requested :post, OPENAI
    assert_not_requested :post, ANTHROPIC
  end

  test "timeouts and unsupported recommendations show only the local comparison" do
    configure("openai")
    request = stub_request(:post, OPENAI).to_timeout
      .then.to_return(response_for("openai", '["send_now"]'))
      .then.to_return(response_for("openai", '["review_frequency","review_topic_fit"]'))
      .then.to_return(response_for("openai", "All messages arrived <script>alert(1)</script>"))
    4.times do
      get @path
      post @path, params: form
      assert_response :see_other
      follow_redirect!
      assert_select "[role=alert]", text: /No usable recommendations/
      assert_select "#outcomes"
      assert_select "#advice", count: 0
      refute_match(/All messages arrived|send_now/, response.body)
    end
    assert_requested request, times: 4
  end

  test "late evidence cannot be displayed with stale recommendations" do
    configure("openai")
    get @path
    stub_request(:post, OPENAI).to_return(response_for("openai", '["hold_uncertain"]'))
    post @path, params: form
    @issue.deliveries.find_by!(status: "unknown").delivery_attempt.record_response!("failed", nil)
    follow_redirect!
    assert_select "#advice", count: 0
    assert_select "[role=alert]", text: /report changed/
  end

  private

  # Commit on another connection after reading delivery totals and before
  # reading receipts. The report must neither block the writer nor mix reads.
  def during_receipt_commit(*broadcasts)
    ids = broadcasts.map { |broadcast| broadcast.deliveries.find_by!(status: "provider_accepted").id }
    reader = Thread.current
    committed = false
    observe = lambda do |*args|
      next if committed || Thread.current != reader
      event = args.last
      next if event[:cached] || !event[:sql].include?('FROM "deliveries"') || !event[:sql].include?("GROUP BY")

      Thread.new do
        Delivery.connection_pool.with_connection do
          Delivery.transaction do
            ids.each do |id|
              delivery = Delivery.find(id)
              delivery.delivery_attempt.delivery_receipts.create!(notification_id: SecureRandom.uuid,
                event: "delivered", received_at: Time.current)
              delivery.update!(status: "delivered")
            end
          end
        end
      end.value
      committed = true
    end
    ActiveSupport::Notifications.subscribed(observe, "sql.active_record") { yield }
    assert committed
    # Rails runs this entire test inside one executor. A browser refresh gets
    # a fresh request cache, even when another connection did the writing.
    ActiveRecord::Base.clear_query_caches_for_current_thread
  end

  def load_review
    Broadcasts::PostSendReview.load(@member, @issue.id)
  end

  def csrf
    css_select("meta[name=csrf-token]").sole["content"]
  end

  def form
    { authenticity_token: csrf, revision: css_select("input[name=revision]").sole["value"] }
  end

  def configure(provider)
    @workspace.configure_model!(provider: provider, model: "review-1", api_key: @key)
    @workspace.select_model!(provider)
  end

  def response_for(provider, text)
    body = provider == "openai" ? { choices: [ { message: { content: text } } ] } : { content: [ { type: "text", text: text } ] }
    { status: 200, body: JSON.generate(body), headers: { "Content-Type" => "application/json" } }
  end
end
