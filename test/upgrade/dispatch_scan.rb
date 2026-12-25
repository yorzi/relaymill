# frozen_string_literal: true

require "digest"

phase = ARGV.fetch(0)
store = File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR"))
abort "Expected a paused dispatch drill" unless ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" &&
  ARGV.one? && %w[seed upgrade restart fallback reapply].include?(phase)
if ENV["RAILS_ENV"] == "production"
  abort "Expected an isolated dispatch drill" unless __dir__ == "/tmp/dispatch-drill" &&
    Dir.pwd == "/rails" && store == "/tmp/dispatch-drill/stores" &&
    ENV["RELAYMILL_KEY_FILE"] == "/tmp/dispatch-drill/instance.keys"
else
  root = File.dirname(store)
  abort "Expected disposable test storage" unless ENV["RAILS_ENV"] == "test" &&
    File.basename(root).start_with?("relaymill-dispatch-upgrade-") && File.dirname(Dir.pwd) == root &&
    File.basename(store) == (%w[fallback reapply].include?(phase) ? "restored" : "live")
end

require File.expand_path("config/environment")
if Rails.env.test?
  require "webmock"
  WebMock.enable!
  WebMock.disable_net_connect!
end
raise unless Rails.env == ENV.fetch("RAILS_ENV") && Broadcasts.dispatch_paused?

%w[primary queue cache cable].each do |role|
  config = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: role)
  raise unless File.realpath(config.database) == File.join(store, "#{Rails.env}_#{role}.sqlite3")
  SQLite3::Database.open(config.database, readonly: true) do |db|
    raise unless db.get_first_value("PRAGMA integrity_check") == "ok" && db.execute("PRAGMA foreign_key_check").empty?
  end
end

class DispatchScanDrill
  SCANS = [ DispatchScheduledBroadcastsJob, DispatchSequenceStepsJob, SubmitMarketingDeliveriesJob ].freeze
  QUEUE = "scan-drill"

  def initialize(db)
    @db = db
    @pending = SolidQueue::Job.where(queue_name: QUEUE, finished_at: nil)
  end

  def run(phase)
    seed_background if phase == "seed"
    rows = background
    before = { "seed" => 0, "upgrade" => 61, "restart" => 3, "fallback" => 3, "reapply" => 61 }.fetch(phase)
    incoming = verify(before)
    drain(before) if before.positive?

    30.times do
      SCANS.each { |job| job.set(queue: QUEUE).perform_later }
    end
    after = %w[seed fallback].include?(phase) ? 61 : 3
    outgoing = verify(after)
    raise unless background == rows && Delivery.none? && DeliveryAttempt.none?
    result = Rails.env.production? ? IO.new(3, "w", autoclose: false) : $stdout
    result.puts "scan #{phase} #{before} #{after} #{rows} #{incoming} #{outgoing}"
    result.flush
  end

  private

  def verify(count)
    jobs = @pending.order(:id).to_a
    raise unless jobs.size == count && jobs.all?(&:ready?)
    raise unless SolidQueue::BlockedExecution.none? && SolidQueue::FailedExecution.none?
    unless count.zero?
      SCANS.each do |scan|
        group = jobs.select { |job| job.class_name == scan.name }
        keyed = count == 3 || scan == SubmitMarketingDeliveriesJob
        raise unless group.size == (keyed ? 1 : 30)
        expected = "#{scan.name}/scan" if keyed
        raise unless group.all? { |job| job.concurrency_key == expected }
        next unless keyed

        job = group.sole
        slot = SolidQueue::Semaphore.find_by!(key: expected)
        raise unless slot.id == job.acquired_semaphore_id && slot.value.zero?
      end
    end
    Digest::SHA256.hexdigest(JSON.generate(jobs.map(&:attributes)))
  end

  def drain(count)
    # Only deserialize the three real job classes. No worker polls the
    # synthetic background queue, even on the fallback revision.
    claims = SolidQueue::ReadyExecution.claim([ QUEUE ], count, nil)
    raise unless claims.size == count && claims.map(&:job_id).sort == @pending.ids.sort
    claims.each(&:perform)
    raise unless @pending.none? && SolidQueue::Semaphore.where.not(value: 1).none?
    raise if SolidQueue::ClaimedExecution.where(job_id: SolidQueue::Job.where(queue_name: QUEUE).select(:id)).exists?
  end

  def seed_background
    raise if SolidQueue::Job.exists?
    @db.transaction do
      @db.execute(<<~SQL)
        WITH RECURSIVE items(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM items WHERE i < 50000)
        INSERT INTO solid_queue_jobs (id, queue_name, class_name, created_at, updated_at)
        SELECT i, 'other', 'QueueFixture', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM items
      SQL
      @db.execute(<<~SQL)
        INSERT INTO solid_queue_claimed_executions (job_id, created_at)
        SELECT id, CURRENT_TIMESTAMP FROM solid_queue_jobs WHERE id % 10 = 0
      SQL
      @db.execute(<<~SQL)
        INSERT INTO solid_queue_ready_executions (job_id, queue_name, created_at)
        SELECT id, queue_name, CURRENT_TIMESTAMP FROM solid_queue_jobs WHERE id % 10 <> 0
      SQL
    end
  end

  def background
    digest = Digest::SHA256.new
    { "jobs" => 50_000, "ready_executions" => 45_000, "claimed_executions" => 5_000 }.each do |table, expected|
      key = table == "jobs" ? "id" : "job_id"
      count = 0
      1.step(50_000, 1_000) do |first|
        rows = @db.select_rows("SELECT * FROM solid_queue_#{table} WHERE #{key} BETWEEN #{first} AND #{first + 999} ORDER BY id")
        count += rows.size
        digest.update(JSON.generate(rows))
      end
      raise unless count == expected
    end
    digest.hexdigest
  end
end

SolidQueue::Record.connection_pool.with_connection { |db| DispatchScanDrill.new(db).run(phase) }
