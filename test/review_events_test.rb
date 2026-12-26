require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"
require_relative "support/sequence_host"

class ReviewEventsTest < ActionDispatch::IntegrationTest
  include SequenceHost
  include ActiveSupport::Testing::ConstantStubbing

  test "only committed new requests reach observers, without the submitted data" do
    listen do
      ApplicationRecord.transaction do
        submit
        submit_broadcast
        raise ActiveRecord::Rollback
      end
      assert_empty @events
      version = submit
      approval = submit_broadcast
      assert_equal approval, BroadcastApproval.submit!(approval.broadcast, @user)
      assert_equal [
        { kind: :sequence, request_id: version.id, stage: :requested },
        { kind: :broadcast, request_id: approval.id, stage: :requested }
      ], @events.map(&:to_h)
      assert_equal [ 0, 0 ], @transactions
      assert @events.all?(&:frozen?)
      assert approval.matches_draft?
      approval.broadcast.update!(subject: "Revision")
      refute approval.reload.matches_draft?
      assert_equal "superseded", approval.status
      assert_equal 2, @events.size
    end
  end

  test "one failing listener cannot veto submission or expose its exception in the log" do
    log = StringIO.new
    stub_const(RelayMill::Reviews, :Registry, RelayMill::ExtensionRegistry.new) do
      registry = RelayMill::Reviews::Registry
      registry.register(:broken, ->(_) { raise "sensitive destination" })
      seen = []
      registry.register(:other, ->(event) { seen << event })
      logger = Rails.logger
      begin
        Rails.logger = ActiveSupport::Logger.new(log)
        approval = submit_broadcast
      ensure
        Rails.logger = logger
      end
      assert_equal "pending", approval.reload.status
      assert_equal approval.id, seen.sole.request_id
      assert_includes log.string, "Review listener failed"
      refute_includes log.string, "sensitive destination"
    end
  end

  test "delivery results wait for all claims and uncertain attempts to settle" do
    listen do
      approval = submit_broadcast
      schedule(approval).start_if_due!(Time.current)
      first, second = approval.delivery_rows.order(:id)
      first.update!(status: "unknown")
      second.update!(status: "failed")
      assert_equal [ :requested ], @events.map(&:stage)
      first.update!(status: "provider_accepted")
      first.update!(status: "delivered")
      assert_equal [ :requested, :processed ], @events.map(&:stage)
      assert_equal approval.id, @events.last.request_id
      assert_equal [ 0, 0 ], @transactions
    end
  end

  test "even a fully suppressed audience signals completion only after commit" do
    listen do
      approval = submit_broadcast
      scheduled = schedule(approval)
      @readers.first(2).each do |identity|
        TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "news")))
      end
      ApplicationRecord.transaction do
        scheduled.start_if_due!(Time.current)
        assert_equal [ :requested ], @events.map(&:stage)
        raise ActiveRecord::Rollback
      end
      assert_equal [ :requested ], @events.map(&:stage)
      scheduled.start_if_due!(Time.current)
      assert_equal %w[suppressed suppressed], approval.delivery_rows.pluck(:status)
      assert_equal [ :requested, :processed ], @events.map(&:stage)
      assert_equal [ 0, 0 ], @transactions
    end
  end

  test "a new review finishes when earlier suppressions leave no new claims" do
    listen do
      original = submit_broadcast
      readers = @readers.first(2)
      readers.each { |reader| reader.update!(subscribed: false) }
      schedule(original)
      blocked = original.delivery_rows.order(:id).pluck(:id, :status, :broadcast_approval_id)
      assert_equal %w[suppressed suppressed], blocked.map(&:second)
      assert_equal :ok, original.revoke!(@user)

      readers.each { |reader| reader.update!(subscribed: true) }
      replacement = BroadcastApproval.submit!(original.broadcast, @user)
      job = schedule(replacement)
      assert_no_difference "DeliveryAttempt.count" do
        2.times { job.start_if_due!(Time.current) }
      end
      assert_equal blocked, replacement.delivery_rows.order(:id).pluck(:id, :status, :broadcast_approval_id)
      assert_equal [ :requested, :requested, :processed ], @events.map(&:stage)
      assert_equal replacement.id, @events.last.request_id
      assert_equal [ 0, 0, 0 ], @transactions
    end
  end

  test "no listeners means no delivery lookup" do
    assert_empty RelayMill::Reviews::Registry.implementations
    assert_no_queries { RelayMill::Reviews.processed(1, 1) }
  end

  private

  def listen
    @transactions = []
    @events = []
    registry = RelayMill::ExtensionRegistry.new
    registry.register(:test, lambda do |event|
      @transactions << ApplicationRecord.connection.open_transactions
      @events << event
    end)
    stub_const(RelayMill::Reviews, :Registry, registry) { yield }
  end

  def submit_broadcast
    draft = @workspace.broadcasts.create!(name: "Internal", topic: "news", channel_type: "email", subject: "Private subject",
      body_markdown: "Private text", scheduled_at: 1.minute.ago, channel_account: @account)
    @readers.first(2).each { |identity| draft.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id) }
    BroadcastApproval.submit!(draft, @user)
  end

  def schedule(approval)
    assert_equal :ok, approval.decide!(@user, "approved")
    Broadcasts::Schedule.new(approval).tap { |job| assert_equal :ok, job.register!(@user) }
  end
end
