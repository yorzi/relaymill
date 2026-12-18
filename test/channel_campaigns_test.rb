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
