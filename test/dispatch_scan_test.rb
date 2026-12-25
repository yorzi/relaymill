# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class DispatchScanTest < ActiveSupport::TestCase
  PAUSE = "RELAYMILL_PAUSE_DISPATCH"
  REVIEW = "RELAYMILL_RESTORE_REVIEW"
  SCANS = {
    DispatchScheduledBroadcastsJob => "BroadcastApproval Load",
    DispatchSequenceStepsJob => "SequenceEnrollment Load",
    SubmitMarketingDeliveriesJob => "Delivery Load"
  }.freeze

  setup do
    @holds = ENV.values_at(PAUSE, REVIEW)
    ENV[PAUSE] = ENV[REVIEW] = "0"
    @times = SCANS.keys.index_with { Time.current.beginning_of_minute }
    @queues = SCANS.keys.index_with { "scan-#{SecureRandom.hex(6)}" }
    @tasks = @queues.to_h do |job, queue|
      assert_kind_of ActiveJob::QueueAdapters::SolidQueueAdapter, job.queue_adapter
      [ job, SolidQueue::RecurringTask.from_configuration(queue, class: job.name,
        queue: queue, args: [], schedule: "every minute") ]
    end
  end

  teardown { ENV[PAUSE], ENV[REVIEW] = @holds }

  test "a backlog retains one independent tick per class through ready and claimed states" do
    # One minute per enqueue, without waiting for wall time or starting a worker.
    30.times { SCANS.each_key { |job| tick(job) } }
    queued = SolidQueue::Job.where(queue_name: @queues.values)
    assert_equal SCANS.keys.index_with(1).transform_keys(&:name), queued.group(:class_name).count
    owners = SCANS.keys.index_with { |job| claim(job) }
    30.times { SCANS.each_key { |job| tick(job) } }
    assert_equal 3, queued.count
    assert_empty SolidQueue::BlockedExecution.where(queue_name: @queues.values)
    owners.each { |job, owner| assert_scan(job, 1) { owner.perform } }
    SCANS.each_key do |job|
      assert tick(job).successfully_enqueued?
      assert_scan(job, 1) { claim(job).perform }
    end
  end

  [ DispatchScheduledBroadcastsJob, DispatchSequenceStepsJob ].each do |job|
    test "#{job.name} respects claim order across a queued legacy tick and a new one" do
      old = legacy(job)
      assert tick(job).successfully_enqueued?
      owner = claim(job)
      late = claim(job, old.queue_name)
      assert_operator late.job_id, :<, owner.job_id
      assert_operator late.id, :>, owner.id
      assert_scan(job, 0) { late.perform }
      assert_scan(job, 1) { owner.perform }

      first = claim(job, legacy(job).queue_name)
      assert tick(job).successfully_enqueued?
      assert_scan(job, 0) { claim(job).perform }
      assert_scan(job, 1) { first.perform }
    end

    test "#{job.name} handles expiry and both holds without disabling the next tick" do
      assert tick(job).successfully_enqueued?
      owner = claim(job)
      travel job.concurrency_duration + 1.minute do
        assert_equal 1, SolidQueue::Semaphore.expired.where(id: owner.job.acquired_semaphore_id,
          key: owner.job.concurrency_key).delete_all
        assert tick(job).successfully_enqueued?
        assert_scan(job, 0) { claim(job).perform }
        assert_scan(job, 1) { owner.perform }
      end
      [ PAUSE, REVIEW ].each do |flag|
        assert tick(job).successfully_enqueued?
        ENV[flag] = "1"
        assert_scan(job, 0) { claim(job).perform }
        ENV[flag] = "0"
        assert tick(job).successfully_enqueued?
        assert_scan(job, 1) { claim(job).perform }
      end
      assert_scan(job, 1) { job.perform_now }
    end
  end

  private

  def tick(job)
    @times[job] += 1.minute
    @tasks.fetch(job).enqueue(at: @times.fetch(job))
  end

  def claim(job, queue = @queues.fetch(job))
    SolidQueue::ReadyExecution.claim([ queue ], 1, nil).sole
  end

  def legacy(job)
    old = job.new.set(queue: "#{@queues.fetch(job)}-old")
    old.define_singleton_method(:concurrency_key) { nil }
    SolidQueue::Job.enqueue(old)
    assert_nil SolidQueue::Job.find(old.provider_job_id).concurrency_key
    old
  end

  def assert_scan(job, expected, &block)
    # Count reads by the real job on an empty primary. A skipped scan must
    # never visit the first page, even after the queue semaphore expires.
    count = 0
    observe = lambda do |event|
      count += 1 if event.payload[:name] == SCANS.fetch(job) && event.payload[:sql].include?("LIMIT")
    end
    assert_no_difference %w[Delivery.count DeliveryAttempt.count] do
      Delivery.uncached { ActiveSupport::Notifications.subscribed(observe, "sql.active_record", &block) }
    end
    assert_equal expected, count
  end
end
