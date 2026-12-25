require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"
require "webmock/minitest"
require_relative "support/sequence_host"

class RecurringHoldTest < ActiveSupport::TestCase
  include SequenceHost
  include ActiveSupport::Testing::ConstantStubbing
  include WebMock::API

  PAUSE = "RELAYMILL_PAUSE_DISPATCH"
  REVIEW = "RELAYMILL_RESTORE_REVIEW"

  setup { @settings = ENV.values_at(PAUSE, REVIEW) }
  teardown { ENV[PAUSE], ENV[REVIEW] = @settings }

  test "a hold on the first step stops the batch reader before a second page" do
    readers = 51.times.map do |i|
      reader = @workspace.contacts.create!(email: "member-#{i}@example.test", name: "Reader #{i}").channel_identities.sole
      reader.update!(subscribed: true)
      %w[news welcome].each { |topic| permit_topic(reader, topic) }
      reader
    end
    attempts = broadcast_to(readers)
    approve(period_limit: readers.size)
    travel 1.minute
    attempts.each { |attempt| assert record_event(attempt) }
    travel 5.minutes
    assert_equal 51, entries.open_records.count

    endpoint = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"
    stub_request(:post, endpoint).to_return do
      ENV[PAUSE] = "1"
      { status: 503 }
    end
    pages = 0
    count = lambda do |event|
      pages += 1 if event.payload[:name] == "SequenceEnrollment Load" && event.payload[:sql].include?("NOT EXISTS")
    end
    ActiveSupport::Notifications.subscribed(count, "sql.active_record") do
      2.times { DispatchSequenceStepsJob.perform_now }
    end
    assert Broadcasts.dispatch_paused?
    assert_equal 1, pages
    assert_requested :post, endpoint, times: 1
    unknown = entries.first.deliveries.sole
    assert_equal "unknown", unknown.status
    token = TopicUnsubscribe.issue(readers.last, topic: "welcome")
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(token), token: token)
    assert_equal "stopped", entries.last.status

    ENV[PAUSE] = "0"
    stub_request(:post, endpoint).to_return { { body: { MessageId: SecureRandom.uuid }.to_json } }
    2.times { DispatchSequenceStepsJob.perform_now }
    assert_requested :post, endpoint, times: 50
    assert_equal 49, Delivery.where(sequence_enrollment: entries, status: "provider_accepted").count
    assert_equal "unknown", unknown.reload.delivery_attempts.sole.outcome
    assert_empty entries.last.deliveries
  end

  test "review during period rollover leaves the window and expiring steps untouched" do
    @steps.first[:expires_minutes] = 30
    approve(period_hours: 1)
    travel 1.minute
    assert record_event(@attempts.first)
    start = @sequence.reload.period_start
    travel 2.hours
    hold = ->(event) { ENV[REVIEW] = "1" if event.payload[:name] == "Sequence Update" }
    ActiveSupport::Notifications.subscribed(hold, "sql.active_record") { RefreshSequenceVersionsJob.perform_now }
    assert Broadcasts.dispatch_paused?
    assert_equal start, @sequence.reload.period_start
    assert_equal "running", entries.sole.status
    ENV[REVIEW] = "0"
    2.times { RefreshSequenceVersionsJob.perform_now }
    assert_equal start + 2.hours, @sequence.reload.period_start
    assert_equal "step_expired", entries.sole.reason
    assert_empty entries.sole.deliveries
  end

  test "a pause during an audience check stops loading the next scheduled broadcast" do
    approvals = 2.times.map do |i|
      draft = @workspace.broadcasts.create!(name: "Issue #{i}", topic: "news", channel_type: "email",
        channel_account: @account, subject: "News", body_markdown: "Notes", scheduled_at: 1.minute.ago)
      draft.add_recipient!(contact_id: @readers.first.contact_id, identity_id: @readers.first.id)
      approval = BroadcastApproval.submit!(draft, @user)
      assert_equal :ok, approval.decide!(@user, "approved")
      assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@user)
      approval
    end
    later = 0
    hold = lambda do |event|
      later += 1 if Broadcasts.dispatch_paused? && event.payload[:name] == "Broadcast Load"
      ENV[PAUSE] = "1" if event.payload[:name] == "MarketingPermission Pluck"
    end
    ActiveSupport::Notifications.subscribed(hold, "sql.active_record") { DispatchScheduledBroadcastsJob.perform_now }
    assert Broadcasts.dispatch_paused?
    assert_equal 0, later
    assert_equal %w[scheduled scheduled], approvals.map { |row| row.reload.schedule_state }
    ENV[PAUSE] = "0"
    2.times { DispatchScheduledBroadcastsJob.perform_now }
    assert_equal %w[sending sending], approvals.map { |row| row.reload.schedule_state }
    assert_equal %w[claiming claiming], Delivery.where(broadcast_approval: approvals).pluck(:status)
  end

  test "a fresh tick after a coalesced hold rechecks due broadcasts and sequence steps" do
    approve
    travel 1.minute
    @attempts.first(2).each { |attempt| assert record_event(attempt) }
    travel 5.minutes
    draft = @workspace.broadcasts.create!(name: "News", topic: "news", channel_type: "email",
      channel_account: @account, subject: "Notes", body_markdown: "News", scheduled_at: 1.minute.ago)
    @readers.first(2).each { |reader| draft.add_recipient!(contact_id: reader.contact_id, identity_id: reader.id) }
    approval = BroadcastApproval.submit!(draft, @user)
    assert_equal :ok, approval.decide!(@user, "approved")
    assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@user)

    queue = "due-#{SecureRandom.hex(6)}"
    jobs = [ DispatchScheduledBroadcastsJob, DispatchSequenceStepsJob ]
    jobs.each { |job| assert job.set(queue: queue).perform_later }
    owners = SolidQueue::ReadyExecution.claim([ queue ], 2, nil)
    assert_equal 2, owners.size
    jobs.each { |job| job.set(queue: queue).perform_later }
    assert_equal 2, SolidQueue::Job.where(queue_name: queue).count
    ENV[REVIEW] = "1"
    owners.each(&:perform)
    assert_equal "scheduled", approval.reload.schedule_state
    assert_empty draft.deliveries
    assert_equal 2, entries.open_records.count

    %w[news welcome].each do |topic|
      token = TopicUnsubscribe.issue(@readers.first, topic: topic)
      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(token), token: token)
    end
    ENV[REVIEW] = "0"
    endpoint = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"
    stub_request(:post, endpoint).to_return { { body: { MessageId: SecureRandom.uuid }.to_json } }
    2.times do
      jobs.each { |job| assert job.set(queue: queue).perform_later }
      SolidQueue::ReadyExecution.claim([ queue ], 2, nil).each(&:perform)
    end
    assert_equal "sending", approval.reload.schedule_state
    assert_equal %w[suppressed claiming], draft.deliveries.order(:channel_identity_id).pluck(:status)
    assert_empty entries.first.deliveries
    assert_equal "provider_accepted", entries.second.deliveries.sole.status
    assert_requested :post, endpoint, times: 1
    assert_equal 6, SolidQueue::Job.where(queue_name: queue).finished.count
  ensure
    SolidQueue::Job.where(queue_name: queue).finished.delete_all if queue
  end

  test "a hold inside an order adapter prevents invoking the next adapter" do
    registry = RelayMill::ExtensionRegistry.new
    calls = []
    %i[first second].each do |key|
      adapter = Object.new
      adapter.define_singleton_method(:order_sources) { |_| [] }
      adapter.define_singleton_method(:enqueue_pending_orders) do
        calls << key
        ENV[REVIEW] = "1" if calls.one?
      end
      registry.register(key, adapter)
    end
    stub_const(RelayMill::Connectors, :Registry, registry) do
      2.times { ScanOrderEventsJob.perform_now }
      assert_equal [ :first ], calls
      ENV[REVIEW] = "0"
      ScanOrderEventsJob.perform_now
      assert_equal %i[first first second], calls
    end
  end
end
