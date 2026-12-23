# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class MarketingScanTest < ActiveSupport::TestCase
  PAUSE = "RELAYMILL_PAUSE_DISPATCH"
  REVIEW = "RELAYMILL_RESTORE_REVIEW"

  setup do
    @holds = ENV.values_at(PAUSE, REVIEW)
    assert_empty Delivery.ready_for_submission
    ENV[PAUSE] = ENV[REVIEW] = "0"
    @queue = "scan-#{SecureRandom.hex(6)}"
    @task = SolidQueue::RecurringTask.from_configuration(@queue, class: SubmitMarketingDeliveriesJob.name,
      queue: @queue, args: [], schedule: "every minute")
    @time = Time.current.beginning_of_minute
    assert_kind_of ActiveJob::QueueAdapters::SolidQueueAdapter, SubmitMarketingDeliveriesJob.queue_adapter
  end

  teardown { ENV[PAUSE], ENV[REVIEW] = @holds }

  test "a recurring tick coalesces while ready or claimed without blocking a later scan" do
    assert tick.successfully_enqueued?
    refute tick.successfully_enqueued?
    owner = claim
    refute tick.successfully_enqueued?
    assert_equal 1, SolidQueue::Job.where(queue_name: @queue).count
    assert_empty SolidQueue::BlockedExecution.where(queue_name: @queue)
    assert_scans(1) { owner.perform }
    assert tick.successfully_enqueued?
    assert_scans(1) { claim.perform }
  end

  test "an expired semaphore cannot let a second claim enter an ongoing scan" do
    assert tick.successfully_enqueued?
    owner = claim
    key = owner.job.concurrency_key
    travel SubmitMarketingDeliveriesJob.concurrency_duration + 1.minute do
      assert_equal 1, SolidQueue::Semaphore.expired.where(id: owner.job.acquired_semaphore_id, key: key).delete_all
      assert tick.successfully_enqueued?
      duplicate = claim
      assert_scans(0) { duplicate.perform }
      assert_scans(1) { owner.perform }
    end
    assert_scans(1) { SubmitMarketingDeliveriesJob.perform_now }
  end

  test "a legacy job without a concurrency key respects the earlier claim even across queues" do
    old = enqueue_legacy
    assert tick.successfully_enqueued?
    owner = claim
    duplicate = claim(old.queue_name)
    assert_operator duplicate.job_id, :<, owner.job_id
    assert_operator duplicate.id, :>, owner.id
    assert_scans(0) { duplicate.perform }
    assert_scans(1) { owner.perform }
  end

  test "a running legacy scan also holds off a new keyed tick" do
    owner = claim(enqueue_legacy.queue_name)
    assert tick.successfully_enqueued?
    assert_scans(0) { claim.perform }
    assert_scans(1) { owner.perform }
    assert tick.successfully_enqueued?
    assert_scans(1) { claim.perform }
  end

  test "each hold prevents a page read and the next tick can scan after both clear" do
    [ PAUSE, REVIEW ].each do |flag|
      assert tick.successfully_enqueued?
      ENV[flag] = "1"
      assert_scans(0) { claim.perform }
      ENV[flag] = "0"
    end
    assert tick.successfully_enqueued?
    assert_scans(1) { claim.perform }
  end

  private

  def tick
    @time += 1.minute
    @task.enqueue(at: @time)
  end

  def enqueue_legacy
    old = SubmitMarketingDeliveriesJob.new.set(queue: "#{@queue}-legacy")
    old.define_singleton_method(:concurrency_key) { nil }
    SolidQueue::Job.enqueue(old)
    assert_nil SolidQueue::Job.find(old.provider_job_id).concurrency_key
    old
  end

  def claim(queue = @queue)
    SolidQueue::ReadyExecution.claim([ queue ], 1, nil).sole
  end

  # Run the actual queue deserializer and scan an empty primary. No sender
  # or worker process is needed to distinguish one scan from a skipped tick.
  def assert_scans(expected, &block)
    scans = 0
    observe = lambda do |event|
      scans += 1 if event.payload[:name] == "Delivery Load" && event.payload[:sql].include?("LIMIT")
    end
    assert_no_difference %w[Delivery.count DeliveryAttempt.count] do
      Delivery.uncached { ActiveSupport::Notifications.subscribed(observe, "sql.active_record", &block) }
    end
    assert_equal expected, scans
  end
end
