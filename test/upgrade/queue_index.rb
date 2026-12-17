# frozen_string_literal: true

require "digest"

packaged = ENV["RAILS_ENV"] == "production"
if packaged
  abort "Expected an isolated queue drill" unless __dir__ == "/tmp/queue-drill" &&
    File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR")) == "/tmp/queue-drill/stores" &&
    ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && Dir.pwd == "/rails"
else
  abort "Expected disposable test storage" unless ENV["RAILS_ENV"] == "test" && ARGV.empty? &&
    File.basename(File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR"))).start_with?("relaymill-queue-upgrade-")
end
require File.expand_path("config/environment")
raise "Dispatch active" if packaged && !Broadcasts.dispatch_paused?

# No worker runs here. The fixture has no executable job payloads.
class QueueIndexDrill
  VERSION = 20261217010000
  INDEX = "index_solid_queue_jobs_on_open_keys"
  ROWS = { "jobs" => 55_500, "ready_executions" => 45_500, "claimed_executions" => 5_000 }.freeze
  # Include a 64-character suffix so the size measurement accounts for long keys.
  SUFFIX = "a" * 64
  LOOKUP = <<~SQL
    SELECT concurrency_key FROM solid_queue_jobs
    WHERE class_name = 'QueueFixture' AND finished_at IS NULL
      AND concurrency_key IN ('queue-1-#{SUFFIX}', 'queue-10-#{SUFFIX}', 'queue-50001-#{SUFFIX}')
    ORDER BY concurrency_key
  SQL

  def initialize(db)
    @db = db
    @migration = db.pool.migration_context
    dir = File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR"))
    @path = File.join(dir, "#{Rails.env}_queue.sqlite3")
    raise unless db.adapter_name == "SQLite" && File.identical?(@path, db.pool.db_config.database)
    raise unless db.equal?(ActiveRecord::Tasks::DatabaseTasks.migration_connection)
    raise unless db.select_value("PRAGMA journal_mode") == "wal"
  end

  def run
    require_empty!
    ActiveRecord::Migration.suppress_messages do
      @migration.run(:down, VERSION)
      seed
      @before = fingerprint
      verify(false)
      measure(:up)
      verify(true)
      @migration.up(VERSION)
      verify(true)
      measure(:down)
      verify(false)
      measure(:up)
      verify(true)
    end
    puts "PASS 55500 jobs, 45500 ready and 5000 claimed unchanged through upgrade, repeat, reversal and reapply"
  end

  def check_phase(phase)
    indexed = case phase
    when "seed"
      require_empty!
      seed
      false
    when "upgrade", "restart", "reapply" then true
    when "reverse", "fallback" then false
    else raise "Unknown queue phase"
    end
    rows = verify(indexed)
    puts "queue #{phase} #{Digest::SHA256.hexdigest(rows.join)}"
  end

  private
    def require_empty!
      raise unless ROWS.keys.all? { |table| @db.select_value("SELECT COUNT(*) FROM solid_queue_#{table}").zero? }
    end

    def seed
      @db.transaction do
        @db.execute(<<~SQL)
          WITH RECURSIVE items(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM items WHERE i < 55500)
          INSERT INTO solid_queue_jobs (id, queue_name, class_name, concurrency_key, finished_at, created_at, updated_at)
          SELECT i, 'test-only', 'QueueFixture', CASE WHEN i <= 55000 THEN 'queue-' || i || '-#{SUFFIX}' END,
            CASE WHEN i BETWEEN 50001 AND 55000 THEN CURRENT_TIMESTAMP END, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          FROM items
        SQL
        @db.execute(<<~SQL)
          INSERT INTO solid_queue_claimed_executions (job_id, created_at)
          SELECT id, CURRENT_TIMESTAMP FROM solid_queue_jobs WHERE id <= 50000 AND id % 10 = 0
        SQL
        @db.execute(<<~SQL)
          INSERT INTO solid_queue_ready_executions (job_id, queue_name, created_at)
          SELECT id, queue_name, CURRENT_TIMESTAMP FROM solid_queue_jobs
          WHERE finished_at IS NULL AND (id % 10 <> 0 OR concurrency_key IS NULL)
        SQL
      end
    end

    def fingerprint
      ROWS.map do |table, expected|
        digest = Digest::SHA256.new
        count = 0
        loop do
          rows = @db.select_rows("SELECT * FROM solid_queue_#{table} WHERE id > #{count} ORDER BY id LIMIT 1000")
          break if rows.empty?
          count += rows.length
          raise "Unexpected fixture IDs" unless rows.last.first == count
          digest.update(JSON.generate(rows))
        end
        raise "Unexpected row count" unless count == expected
        digest.hexdigest
      end
    end

    def verify(indexed)
      rows = fingerprint
      raise "Queue rows changed" if @before && rows != @before
      raise unless @db.select_value("PRAGMA integrity_check") == "ok" && @db.select_rows("PRAGMA foreign_key_check").empty?
      raise unless @db.select_values(LOOKUP) == [ "queue-1-#{SUFFIX}", "queue-10-#{SUFFIX}" ]
      raise unless @migration.get_all_versions.include?(VERSION) == indexed
      raise unless @db.index_exists?(:solid_queue_jobs, nil, name: INDEX) == indexed
      plan = @db.select_rows("EXPLAIN QUERY PLAN #{LOOKUP}")
      raise unless plan.any? { |row| row.last.include?(INDEX) } == indexed
      rows
    end

    def used_bytes
      (@db.select_value("PRAGMA page_count") - @db.select_value("PRAGMA freelist_count")) * @db.select_value("PRAGMA page_size")
    end

    def measure(direction)
      raise unless @db.select_rows("PRAGMA wal_checkpoint(TRUNCATE)") == [ [ 0, 0, 0 ] ]
      before = used_bytes
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @migration.run(direction, VERSION)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      wal = File.size?("#{@path}-wal") || 0
      puts format("queue migration %s ms=%.2f used_delta_bytes=%d wal_after_bytes=%d", direction, elapsed * 1000, used_bytes - before, wal)
    end
end

# Rails migrations use the task connection even when called through a model pool.
ActiveRecord::Tasks::DatabaseTasks.with_temporary_connection(SolidQueue::Record.connection_db_config) do |db|
  drill = QueueIndexDrill.new(db)
  packaged ? drill.check_phase(ARGV.fetch(0)) : drill.run
end
