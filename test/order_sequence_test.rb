require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"
require "webmock/minitest"
require_relative "support/sequence_host"
require_relative "../db/migrate/20261215000900_allow_verified_order_sources"
require_relative "../db/migrate/20261215001100_allow_expired_checkout_sources"

class OrderSequenceTest < ActionDispatch::IntegrationTest
  include SequenceHost
  include WebMock::API
  include ActiveSupport::Testing::ConstantStubbing
  Orders = RelayMill::Connectors::Orders

  class Adapter
    attr_accessor :source, :events, :scans
    def initialize(source)
      @source = source
      @events = {}
      @scans = 0
    end

    def order_sources(*) = [ source ]
    def paid_order(_, _, reference) = events[reference]
    def expired_checkout(_, _, reference) = events[reference]
    def order_settings_path(id) = "/example/#{id}/orders"
    def enqueue_pending_orders = self.scans += 1
  end

  test "contact pages offer a separate blank order search only to admins with a local lookup" do
    with_orders do
      get new_session_path
      post session_path, params: { email_address: @user.email_address, password: @password,
        authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
      directory = workspace_contacts_path(@workspace)
      profile = workspace_contact_path(@workspace, @readers.first.contact)
      get directory
      assert_response :success
      assert_select ".order-lookup", count: 0
      @adapter.define_singleton_method(:order_lookup_path) { |id| "/example/#{id}/lookup" }
      [ directory, profile ].each do |path|
        get path
        assert_response :success
        assert_select ".order-lookup a[href='/example/#{@workspace.id}/lookup'][rel='noreferrer'][data-turbo='false']",
          text: "Find order by ID", count: 1
      end
      @user.update!(locale: "zh-CN")
      get profile
      assert_select ".order-lookup a", text: "按编号查找订单"
      %w[editor viewer].each do |role|
        @membership.update!(role:)
        [ directory, profile ].each do |path|
          get path
          assert_response :success
          assert_select ".order-lookup", count: 0
        end
      end
      @membership.update!(role: "admin")
      [ nil, "https://example.test", "//example.test", "/lookup?contact=1", "/lookup#address" ].each do |invalid|
        @adapter.define_singleton_method(:order_lookup_path) { |_| invalid }
        get directory
        assert_select ".order-lookup", count: 0
      end
    end
  end

  test "the installed connection is bound to workspace and revision in the approval" do
    with_orders do
      @user.update!(locale: "zh-CN")
      get new_session_path
      post session_path, params: { email_address: @user.email_address, password: @password,
        authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
      get "/"
      assert_select "a[href='/example/#{@workspace.id}/orders']", text: "支付连接"
      get new_workspace_sequence_path(@workspace)
      assert_select "option[value='fixture/orders']", text: "已核验的付款订单 · Synthetic shop"
      assert_empty Orders.sources(@workspace.id + 1)
      assert_raises(SequenceVersion::Invalid) { submit(connector_source: "fixture/missing") }
      version = approve(connector_source: "fixture/orders")
      assert_nil version.source_account_id
      assert_equal "order.paid", version.intent["trigger"]
      assert_equal "order_paid", version.source_topic
      get review_workspace_sequence_path(@workspace, @sequence, version)
      assert_select "h2", text: "已核验的付款订单"
      assert_select ".approval-scope", /Synthetic shop/
      assert_raises(ActiveRecord::IrreversibleMigration) { AllowVerifiedOrderSources.new.down }
      @adapter.source = @adapter.source.with(revision: "rotated")
      refute version.matches?
      RefreshSequenceVersionsJob.perform_now
      assert_equal "superseded", version.reload.status
      @membership.update!(role: "editor")
      get "/"
      assert_select "a[href='/example/#{@workspace.id}/orders']", count: 0
    end
  end

  test "checkout expiry needs its own approval and remains bound to the verified event type" do
    with_orders do
      paid = approve(connector_source: "fixture/orders")
      travel 1.minute
      identity = @readers.first
      reference = event(identity)
      expired = Orders::ExpiredEvent.new(**@adapter.events.fetch(reference).to_h)
      @adapter.events[reference] = expired
      enroll(reference)
      assert_empty entries

      # Even reusing a key and revision cannot turn a paid approval into a reminder.
      @adapter.source = Orders::ExpiredSource.new(**@adapter.source.to_h)
      refute paid.matches?
      enroll(reference)
      assert_empty entries
      travel 1.second
      version = approve(connector_source: "fixture/orders", source_topic: "order_paid")
      assert_equal "checkout_expired", version.source_topic
      assert_equal "checkout.expired", version.intent["trigger"]
      assert_raises(ActiveRecord::IrreversibleMigration) { AllowExpiredCheckoutSources.new.down }
      travel 1.minute
      enroll(event(identity))
      assert_empty entries
      enroll(reference)
      assert_equal "before_approval", entries.sole.reason
      fresh = event(identity)
      @adapter.events[fresh] = expired.with(reference: fresh, occurred_at: Time.current)
      2.times { enroll(fresh) }
      assert_equal 1, @sequence.reload.used
      assert_equal "running", entries.last.status
      @adapter.events.delete(fresh)
      travel 6.minutes
      DispatchSequenceStepsJob.perform_now
      assert_equal "unverified_enrollment", entries.last.reason
      assert_empty entries.open_records
      assert_empty entries.last.deliveries
    end
  end

  test "a replay consumes one slot and each scheduled step rechecks the original order" do
    with_orders do
      version = approve(connector_source: "fixture/orders", period_limit: 1)
      travel 1.minute
      reference = event(@readers.first)
      race(2) { enroll(reference) }
      enroll(reference)
      assert_equal 1, @sequence.reload.used
      assert_equal "running", entries.sole.status
      assert_nil entries.sole.source_attempt
      assert_equal version.steps.first, entries.sole.current_step
      enroll(event(@readers.second))
      assert_equal "limit_reached", entries.last.reason
      api = stub_request(:post, "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails")
        .to_return_json(body: { MessageId: "synthetic-order-step" })
      travel 6.minutes
      DispatchSequenceStepsJob.perform_now
      assert_requested api, times: 1
      assert_equal version.steps.second, entries.first.current_step
      @adapter.events.clear
      travel 1.hour
      DispatchSequenceStepsJob.perform_now
      assert_requested api, times: 1
      assert_equal "unverified_enrollment", entries.first.reason
      assert_equal "stopped", entries.first.status
    end
  end

  test "unproven, early, unrelated and unpermitted orders cannot enroll" do
    with_orders do
      version = approve(connector_source: "fixture/orders")
      travel 1.minute
      enroll(SecureRandom.hex(16))
      enroll(event(@readers.first, workspace_id: @workspace.id + 1))
      enroll(event(@readers.first, revision: "stale"))
      assert_empty entries
      enroll(event(@readers.first, occurred_at: version.effective_at - 1.second))
      enroll(event(@readers.first, occurred_at: version.effective_at))
      enroll(event(@readers.first, occurred_at: 1.hour.from_now))
      @readers.second.update!(subscribed: false)
      enroll(event(@readers.second))
      @readers.last.marketing_permissions.find_by!(topic: "welcome").update!(granted_at: Time.current)
      enroll(event(@readers.last))
      assert_equal %w[before_approval order_unproven time_unproven no_permission permission_unproven], entries.pluck(:reason)
      assert_equal 0, @sequence.reload.used
      assert_empty entries.open_records
    end
  end

  test "a paused scanner cannot consume orders and withdrawal stops later steps" do
    with_orders do
      previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
      approve(connector_source: "fixture/orders")
      travel 1.minute
      ref = event(@readers.first)
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      ScanOrderEventsJob.perform_now
      enroll(ref)
      assert_equal 0, @adapter.scans
      assert_empty entries
      ENV["RELAYMILL_PAUSE_DISPATCH"] = nil
      ScanOrderEventsJob.perform_now
      assert_equal 1, @adapter.scans
      enroll(ref)
      SequenceEnrollment.suppress!(@workspace.id, @readers.first.address_digest, topic: "welcome")
      assert_equal "stopped", entries.sole.status
      assert_equal "suppressed", entries.sole.reason
    ensure
      ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
    end
  end

  private

  def with_orders
    registry = RelayMill::ExtensionRegistry.new
    @adapter = Adapter.new(Orders::Source.new(@workspace.id, "fixture/orders", "current", "Synthetic shop"))
    registry.register(:fixture, @adapter)
    stub_const(RelayMill::Connectors, :Registry, registry) { yield }
  end

  def enroll(reference)
    Sequences::Enroll.from_order(workspace_id: @workspace.id, key: "fixture/orders", reference:)
  end

  def event(identity, **overrides)
    reference = SecureRandom.hex(16)
    @adapter.events[reference] = Orders::Event.new(@workspace.id, "fixture/orders", "current", reference,
      Time.current, identity.contact_id, identity.id, identity.address_version, identity.address_digest).with(**overrides)
    reference
  end
end
