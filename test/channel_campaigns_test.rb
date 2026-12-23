require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"

class ChannelCampaignsTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::ConstantStubbing
  Campaigns = RelayMill::Channels::Campaigns

  test "only local campaign links appear in the selected workspace" do
    password = SecureRandom.hex(18)
    user = User.create!(email_address: "channel-owner@example.test", password:, locale: "zh-CN")
    workspace = Workspace.create!(name: "First")
    other = Workspace.create!(name: "Other")
    member = workspace.memberships.create!(role: "editor", user:)
    other.memberships.create!(role: "viewer", user:)
    get new_session_path
    post session_path, params: { email_address: user.email_address, password:, authenticity_token: csrf }
    assert_response :redirect
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      register(:local, :campaign_link) { |id, locale| Campaigns::Link.new("Review #{locale}", "/extension/#{id}/reviews") }
      register(:broken, :campaign_link) { raise "not available" }
      register(:foreign, :campaign_link) { Campaigns::Link.new("External", "//example.test") }
      register(:invalid, :campaign_link) { Campaigns::Link.new("Invalid", "/a/../other") }
      assert_empty Campaigns.links(nil, "en")
      assert_equal [ "Review en" ], Campaigns.links(member, "en").map(&:label)
      get root_path
      assert_response :success
      assert_select "a[href='/extension/#{workspace.id}/reviews']", text: "Review zh-CN"
      post select_workspace_path(other), params: { authenticity_token: csrf }
      get root_path
      assert_select "a[href='/extension/#{workspace.id}/reviews']", count: 0
      assert_select "a[href='/extension/#{other.id}/reviews']", count: 1
    end
  end

  test "the home page includes only visible counts and each link opens the corresponding pending queue" do
    password = SecureRandom.hex(16)
    user = User.create!(email_address: "member@example.test", password:)
    workspace = Workspace.create!(name: "Home")
    other = Workspace.create!(name: "Other")
    workspace.memberships.create!(user:, role: "viewer", approver: true)
    other.memberships.create!(user:, role: "viewer")
    broadcast = workspace.broadcasts.create!(name: "Hidden title", topic: "weekly", channel_type: "email")
    broadcast.broadcast_approvals.create!(status: "pending", submitted_by: user, intent: { body_markdown: "Private" },
      intent_digest: SecureRandom.hex(32), snapshot: [ [ "private identity" ] ], sender: { name: "private sender" })
    get new_session_path
    post session_path, params: { email_address: user.email_address, password:, authenticity_token: csrf }
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      %w[alpha beta].each do |key|
        register(key, :pending_reviews) do |member, locale|
          next unless member.approver?
          Campaigns::Pending.new(Campaigns::Link.new("#{key} #{locale}", "/extension/workspaces/#{member.workspace_id}/#{key}?view=pending"), 1)
        end
      end
      assert_no_difference %w[Delivery.count BroadcastApproval.count SolidQueue::Job.count] do
        get root_path
        assert_response :success
        assert_select "#pending-reviews[data-total='3']" do
          assert_select "h2", text: "3 pending requests"
          assert_select "a[data-count='1']", count: 3
          assert_select "a[data-count='0']", count: 1
          assert_select "a[href=?]", workspace_reviews_path(workspace, kind: "broadcasts", view: "pending")
          assert_select "a[href=?]", workspace_reviews_path(workspace, kind: "sequences", view: "pending")
          assert_select "a[href=?]", "/extension/workspaces/#{workspace.id}/alpha?view=pending", text: /alpha en/
        end
        assert_no_match(/Hidden title|private sender|private identity/, response.body)
        get workspace_reviews_path(workspace)
        assert_select ".linked-reviews a[data-count='1']", count: 2
        post select_workspace_path(other), params: { authenticity_token: csrf }
        get root_path
        assert_select "#pending-reviews[data-total='0'] a", count: 2
        assert_select "#pending-reviews a[href*='extension']", count: 0
      end
    end
  end

  test "invalid extension counts never turn into a reassuring zero or a foreign link" do
    password = SecureRandom.hex(16)
    user = User.create!(email_address: "reader@example.test", password:, locale: "zh-CN")
    workspace = Workspace.create!(name: "Home")
    workspace.memberships.create!(user:, role: "viewer")
    get new_session_path
    post session_path, params: { email_address: user.email_address, password:, authenticity_token: csrf }
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      register(:broken, :pending_reviews) { raise "private error" }
      [ [ "//example.test/path", 4 ], [ "/ext/workspaces/#{workspace.id + 1}/test?view=pending", 1 ],
        [ "/ext/workspaces/#{workspace.id}/count?view=pending", -2 ],
        [ "/ext/workspaces/#{workspace.id}/bad?view=pending&view=history", 2 ] ].each_with_index do |(path, count), i|
        register("broken-#{i}", :pending_reviews) { Campaigns::Pending.new(Campaigns::Link.new("bad link", path), count) }
      end
      get root_path
      assert_response :success
      assert_select "#pending-reviews[data-total]", count: 0
      assert_select "#pending-reviews p", text: /部分待审批数量暂时无法读取/
      assert_select "#pending-reviews a", count: 2
      assert_no_match(/bad link|private error/, response.body)
    end
  end

  test "the existing clock also reaches optional channels and respects the dispatch hold" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    calls = []
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      register(:broken, :dispatch_campaigns_due) { raise "private channel" }
      register(:active, :dispatch_campaigns_due) { |now| calls << now }
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      DispatchScheduledBroadcastsJob.perform_now
      assert_empty calls
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      freeze_time do
        DispatchScheduledBroadcastsJob.perform_now
        assert_equal [ Time.current.utc ], calls
      end
    end
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "restore review holds the extension clock independently of the dispatch setting" do
    prior = ENV["RELAYMILL_PAUSE_DISPATCH"]
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    calls = []
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      register(:active, :dispatch_campaigns_due) { |now| calls << now }
      ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
      [ nil, "0" ].each do |value|
        ENV["RELAYMILL_PAUSE_DISPATCH"] = value
        DispatchScheduledBroadcastsJob.perform_now
        assert_empty calls
      end
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
      DispatchScheduledBroadcastsJob.perform_now
      assert_empty calls
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      DispatchScheduledBroadcastsJob.perform_now
      assert_equal 1, calls.size
    end
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = prior
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
  end

  test "a paused guide separates recorded history from current email schedules and visible lists" do
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
    user = User.create!(email_address: "reader@example.test", password: SecureRandom.hex(16))
    workspace = Workspace.create!(name: "Current")
    other = Workspace.create!(name: "Elsewhere")
    member = workspace.memberships.create!(role: "editor", user:)
    other.memberships.create!(role: "viewer", user:)
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: user.password, authenticity_token: csrf }
    path = workspace_guide_path(workspace)
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      calls = []
      register(:alpha, :recovery_review) do |membership, locale|
        calls << [ membership.id, locale ]
        next unless membership.role == "editor"
        Campaigns::Recovery.new("alpha", "Reports", "/ext/workspaces/#{membership.workspace_id}/reports", 1, 0, 3, nil)
      end
      register(:beta, :recovery_review) do |membership, locale|
        Campaigns::Recovery.new("beta", "History", nil, 4, nil, 2, 1) if membership.approver?
      end
      get path
      assert_response :success
      assert_select "#channel-recovery", count: 0
      assert_empty calls

      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      assert_no_difference %w[Delivery.count BroadcastApproval.count SolidQueue::Job.count] do
        get path
        assert_equal [ [ member.id, "en" ] ], calls
        assert_select "#scheduled-broadcasts strong", text: /no approved email broadcasts/
        assert_select "#channel-recovery" do
          assert_select "a[href=?]", "/ext/workspaces/#{workspace.id}/reports"
          assert_select "[data-channel=alpha] dd", count: 3
          assert_select "[data-metric=sending]", text: "0"
          assert_select "[data-metric=unknown]", text: "3"
          assert_select "[data-channel=beta], form, input, button, [role=alert]", count: 0
        end

        member.update!(approver: true)
        ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
        ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
        get path, params: { locale: "zh-CN" }
        assert_equal [ member.id, "zh-CN" ], calls.last
        assert_select '#restore-checks a[href="#channel-recovery"]'
        assert_select "#channel-recovery h2", text: /其他通道/
        assert_select "[data-channel=beta]" do
          assert_select "a", count: 0
          assert_select "[data-metric=unattempted]", text: "1"
          assert_select "[data-metric=scheduled]", text: "4"
          assert_select "[data-metric=unknown]", text: "2"
        end
        assert_equal "en", user.reload.locale
        post select_workspace_path(other), params: { authenticity_token: csrf }
        get workspace_guide_path(other)
        assert_response :success
        assert_select "#channel-recovery", count: 0
        before_switch = calls.dup
        get path
        assert_response :success
        assert_select "form[action=?]", workspace_switch_path
        assert_select "#channel-recovery, [data-channel]", count: 0
        assert_equal before_switch, calls
        member.destroy!
        get path
        assert_response :not_found
        assert_equal before_switch, calls
      end
    end
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
  end

  test "old schedulers and missing counts require a manual check without publishing bad links or partial rows" do
    member = Struct.new(:workspace_id).new(8)
    stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
      register(:preview, :campaign_link) { nil }
      assert_not Campaigns.recovery_reviews(member, "en").incomplete
      register(:older, :dispatch_campaigns_due) { raise "cannot call a scheduler" }
      assert Campaigns.recovery_reviews(member, "en").incomplete
    end
    bad = [
      -> { raise "hidden" },
      -> { Campaigns::Recovery.new("off", "Off", "//example.test", 0, 1, 1, nil) },
      -> { Campaigns::Recovery.new("other", "Other", "/workspaces/9/items", 0, 1, 1, nil) },
      -> { Campaigns::Recovery.new("more", "More", nil, 1, nil, 1, 2) },
      -> { Campaigns::Recovery.new("minus", "Minus", nil, 1, -1, 0, nil) },
      -> { Campaigns::Recovery.new("missing", "Missing", nil, 1, nil, nil, 1) },
      -> { Campaigns::Recovery.new("both", "Both", nil, 1, 1, 1, 1) }
    ]
    bad.each do |row|
      stub_const(RelayMill::Channels, :Registry, RelayMill::ExtensionRegistry.new) do
        register(:broken, :recovery_review) { |*, **| row.call }
        summary = Campaigns.recovery_reviews(member, "en")
        assert summary.incomplete
        assert_empty summary.items
      end
    end
  end

  private

  def register(name, method, &block)
    channel = Object.new
    channel.define_singleton_method(method, &block)
    RelayMill::Channels::Registry.register(name, channel)
  end

  def csrf
    Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')["content"]
  end
end
