# frozen_string_literal: true

require_relative "../../config/environment"
require "minitest/autorun"
require "socket"
require "timeout"

# Only the wrapper creates these synthetic tables, in its disposable database.
module StorageQualification
  class Contact < ActiveRecord::Base
    self.table_name = "s0_contacts"
  end

  class Delivery < ActiveRecord::Base
    self.table_name = "s0_deliveries"
  end

  class SyntheticSender
    def deliver(payload)
      raise ArgumentError, "Missing synthetic delivery ID" unless payload.is_a?(Integer)
      ActiveRecord::Base.connection_pool.with_connection(&:open_transactions)
    end
  end

  class LoopbackAdapter
    attr_reader :depths

    def initialize(port)
      @port = port
      @depths = []
    end

    def deliver(payload)
      transmit("deliver #{payload}")
    end

    def generate(prompt)
      transmit("generate #{prompt}")
    end

    private

    def transmit(message)
      depths << ActiveRecord::Base.connection_pool.with_connection(&:open_transactions)
      TCPSocket.open("127.0.0.1", @port) { |socket| socket.puts(message) }
    end
  end

  class WorkerErrors
    attr_reader :unhandled

    def initialize
      @unhandled = Queue.new
    end

    def report(error, handled:, **)
      unhandled << error.class.name unless handled
    end
  end

  class DeliveryJob < ActiveJob::Base
    self.queue_adapter = :solid_queue
    queue_as :storage_qualification
    class_attribute :write_started, :reads_finished, :ready, :release

    def perform(id, synchronize_reader)
      delivery = Delivery.find(id)
      if self.class.ready
        self.class.ready.count_down
        raise "Concurrent workers timed out" unless self.class.release.wait(25)
        # Keep all 50 jobs active during the foreground read window. Other
        # writers may contend only after the first transaction has started.
        unless synchronize_reader || self.class.write_started.wait(10)
          raise "Concurrent writer never started"
        end
      end
      delivery.with_lock do
        delivery.update!(state: "sending")
        if synchronize_reader
          self.class.write_started.count_down
          raise "Foreground reader timed out" unless self.class.reads_finished.wait(10)
        end
      end
      send_depth = OutboundCalls.deliver(sender: SyntheticSender.new, payload: id)
      delivery.update!(state: "accepted", send_depth: send_depth, worker_id: Thread.current.object_id)
    end
  end
end

class StorageQualificationTest < Minitest::Test
  include StorageQualification
  JOBS = 50
  READS = 50
  CONCURRENT = ENV["RELAYMILL_TEST_CONCURRENT"] == "1"

  def models
    { "primary" => ActiveRecord::Base, "queue" => SolidQueue::Record,
      "cache" => SolidCache::Record, "cable" => SolidCable::Record }
  end

  def setup
    directory = ENV.fetch("RELAYMILL_STORAGE_DIR")
    raise "Run bin/test-storage-s0" unless Rails.env.test? && File.basename(directory).start_with?("relaymill-storage-s0-")
    models.each do |role, model|
      expected = File.join(directory, "test_#{role}.sqlite3")
      assert_equal expected, model.connection_pool.db_config.database
    end
  end

  def test_four_wal_files_and_component_routing
    files = models.map do |role, model|
      model.connection_pool.with_connection do |db|
        assert_equal "wal", db.select_value("PRAGMA journal_mode"), role
        main = db.select_all("PRAGMA database_list").find { |row| row["name"] == "main" }
        assert File.identical?(main.fetch("file"), model.connection_pool.db_config.database), role
        File.realpath(main.fetch("file"))
      end
    end
    assert_equal 4, files.uniq.size
    assert_instance_of SolidCache::Store, Rails.cache
    assert Rails.cache.write("s0-layout", "cache database")
    assert_equal "cache database", Rails.cache.read("s0-layout")
    assert_operator SolidCache::Entry.count, :>, 0
    before = SolidCable::Message.count
    ActionCable.server.broadcast("s0-layout", { event: "synthetic" })
    ActionCable.server.pubsub.shutdown # Drain the asynchronous batched writer.
    assert_equal before + 1, SolidCable::Message.count
  end

  def test_index_for_unfinished_jobs_with_concurrency_keys
    SolidQueue::Job.connection_pool.with_connection do |db|
      index = db.indexes(:solid_queue_jobs).find { |item| item.name == "index_solid_queue_jobs_on_open_keys" }
      refute_nil index
      assert_equal %w[class_name finished_at concurrency_key], index.columns
      assert_equal "finished_at IS NULL AND concurrency_key IS NOT NULL", index.where

      SolidQueue::Job.transaction do
        rows = [ [ "first", nil ], [ "second", nil ], [ nil, nil ], [ "finished", Time.current ] ].map do |key, finished|
          { queue_name: "index_test", class_name: "StorageProbe", concurrency_key: key, finished_at: finished,
            created_at: Time.current, updated_at: Time.current }
        end
        SolidQueue::Job.insert_all!(rows)
        sql = <<~SQL
          SELECT DISTINCT concurrency_key FROM solid_queue_jobs
          WHERE class_name = 'StorageProbe' AND finished_at IS NULL AND concurrency_key IN ('first', 'second', 'finished')
        SQL
        assert_equal %w[first second], db.select_values(sql).sort
        plan = db.select_rows("EXPLAIN QUERY PLAN #{sql}").map(&:last)
        assert plan.any? { |step| step.include?(index.name) }, plan.inspect
        raise ActiveRecord::Rollback
      end
    end
  end

  def test_sender_and_model_transports_outside_transactions
    TCPServer.open("127.0.0.1", 0) do |receiver|
      adapter = LoopbackAdapter.new(receiver.local_address.ip_port)
      OutboundCalls.deliver(sender: adapter, payload: "message")
      OutboundCalls.generate(client: adapter, prompt: "prompt")
      received = 2.times.map do
        socket = receiver.accept_nonblock
        begin
          socket.read.chomp
        ensure
          socket.close
        end
      end
      assert_equal [ "deliver message", "generate prompt" ], received
      assert_equal [ 0, 0 ], adapter.depths

      models.each_value do |model|
        model.transaction do
          assert_raises(OutboundCalls::OpenTransaction) { OutboundCalls.deliver(sender: adapter, payload: "message") }
          assert_raises(OutboundCalls::OpenTransaction) { OutboundCalls.generate(client: adapter, prompt: "prompt") }
        end
      end
      assert_nil IO.select([ receiver ], nil, nil, 0), "A denied call opened a socket"
      assert_equal [ 0, 0 ], adapter.depths, "A denied call reached a provider"
    end
  end

  def test_queued_delivery_and_concurrent_segment_reads
    ActiveRecord::Base.connection_pool.with_connection do |db|
      db.create_table(:s0_contacts) do |t|
        t.integer :workspace_id, null: false
        t.boolean :subscribed, null: false
      end
      db.create_table(:s0_deliveries) do |t|
        t.references :contact, null: false
        t.string :state, null: false
        t.integer :send_depth
        t.integer :worker_id
      end
    end
    contacts = Contact.insert_all!([ { workspace_id: 1, subscribed: true } ] * JOBS, returning: :id)
    Contact.create!(workspace_id: 2, subscribed: true)
    Contact.create!(workspace_id: 1, subscribed: false)
    deliveries = contacts.rows.flatten.map { |id| Delivery.create!(contact_id: id, state: "queued") }
    DeliveryJob.write_started = Concurrent::CountDownLatch.new(1)
    DeliveryJob.reads_finished = Concurrent::CountDownLatch.new(1)
    if CONCURRENT
      DeliveryJob.ready = Concurrent::CountDownLatch.new(JOBS)
      DeliveryJob.release = Concurrent::CountDownLatch.new(1)
    end
    jobs = deliveries.map { |d| DeliveryJob.perform_later(d.id, d == deliveries.first) }
    ids = jobs.map(&:job_id)
    assert_equal JOBS, SolidQueue::Job.where(active_job_id: ids).count
    errors = WorkerErrors.new
    Rails.error.subscribe(errors)
    worker = SolidQueue::Worker.new(queues: [ "storage_qualification" ], threads: CONCURRENT ? JOBS : 3, polling_interval: 0.02)
    worker.start
    begin
      if CONCURRENT
        assert DeliveryJob.ready.wait(20), "Only #{JOBS - DeliveryJob.ready.count} jobs reached the start barrier"
        DeliveryJob.release.count_down
      end
      assert DeliveryJob.write_started.wait(15), "No delivery writer entered its transaction"
      ActiveRecord::Base.uncached do
        assert_equal "queued", deliveries.first.reload.state, "An uncommitted delivery change became visible"
        READS.times { assert_equal JOBS, Contact.where(workspace_id: 1, subscribed: true).count }
        assert_equal JOBS, Delivery.where(state: "queued").count if CONCURRENT
      end
    ensure
      DeliveryJob.release&.count_down
      DeliveryJob.reads_finished.count_down
    end
    Timeout.timeout(30) do
      until SolidQueue::Job.where(active_job_id: ids).where.not(finished_at: nil).count == JOBS
        raise "Solid Queue recorded a failed job" if SolidQueue::FailedExecution.exists?
        sleep 0.02
      end
    end
    assert_empty SolidQueue::FailedExecution.all
    assert_equal JOBS, Delivery.where(state: "accepted", send_depth: 0).count
    threads = Delivery.distinct.count(:worker_id)
    assert_operator threads, :>=, CONCURRENT ? JOBS : 2
    assert errors.unhandled.empty?, "Rails reported an unhandled worker error"
    puts "Solid Queue finished #{JOBS} deliveries on #{threads} threads. #{READS} uncached segment reads overlapped an open write transaction."
  ensure
    worker&.stop
    Rails.error.unsubscribe(errors) if errors
  end
end
