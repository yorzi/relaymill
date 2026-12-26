# frozen_string_literal: true

module ReviewRun
  class Measurement
    attr_reader :windows

    def initialize
      @owner = Thread.current
      @gate = Queue.new
      @windows = []
      @begin_times = {}
    end

    def handoff
      raise if @locked || @windows.empty?
      previous = @windows.size
      started = now
      raise unless yield
      elapsed = now - started
      raise if @locked
      @handoff_time = @handoff_time.to_f + elapsed
      @handoff_writer = @handoff_writer.to_f + @windows.drop(previous).sum { |a, b| b - a }
    end

    def measure(actions)
      ready = Queue.new
      jobs = actions.transform_values do |action|
        Thread.new do
          ready << true
          @gate.pop
          next unless @released

          Array(action).map { |request| time_request(request) }
        end
      end
      jobs.size.times { ready.pop }
      subscription = ActiveSupport::Notifications.monotonic_subscribe("sql.active_record", method(:observe))
      started = now
      yield self
      finished = now
      @gate.close
      results = jobs.transform_values(&:value)
      raise if @locked || @windows.empty?

      metrics = { elapsed_ms: ms(finished - started), transactions: @windows.size,
        max_writer_ms: ms(@windows.map { |a, b| b - a }.max), writer_ms: ms(@windows.sum { |a, b| b - a }) }
      metrics.merge!(request_metrics(results, @windows, actions))
      if @handoff_time
        metrics.merge!(handoff_ms: ms(@handoff_time), handoff_writer_ms: ms(@handoff_writer))
      end
      metrics
    ensure
      @gate.close
      jobs&.each_value(&:join)
      ActiveSupport::Notifications.unsubscribe(subscription) if subscription
    end

    # The worker and the local request process share the monotonic clock.
    # Only worker writes count as contenders for the parent’s requests.
    def request_metrics(results, windows, actions = results)
      metrics = {}
      results.each do |name, rows|
        durations = rows.map { |first, last, _, _| last - first }
        if rows.one? && !actions.fetch(name).is_a?(Array)
          metrics[:"#{name}_ms"] = ms(durations.first)
        else
          metrics[:"#{name}_requests"] = rows.size
          metrics[:"#{name}_max_ms"] = ms(durations.max)
        end
        metrics[:"#{name}_overlap"] = rows.count { |first, last, _, _| windows.any? { |a, b| first < b && a < last } }
        metrics[:"#{name}_contended"] = rows.count do |_, _, times, _|
          times.any? { |t| windows.any? { |a, b| a <= t && t < b } }
        end
        metrics[:"#{name}_5xx"] = rows.count { |row| (500..599).cover?(row.last) }
        metrics[:"#{name}_exception"] = rows.count { |row| row.last == 0 }
        metrics[:"#{name}_ok"] = rows.count { |row| row.last == POSTS.fetch(name) }
      end
      metrics
    end

    # A thread may serve multiple requests. Assign each attempted BEGIN
    # only to the request that made it, including failed transactions.
    def time_request(request)
      times = @begin_times[Thread.current] = []
      first = now
      status = begin
        request.call
      rescue StandardError
        0
      end
      [ first, now, times, status ]
    ensure
      @begin_times.delete(Thread.current)
    end

    private

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def ms(seconds)
      (seconds * 1000).round(3)
    end

    # With Rails 8.1 SQLite uses BEGIN IMMEDIATE for writes. Estimate the
    # writer window from successful BEGIN completion through COMMIT/ROLLBACK
    # completion. Exclude time waiting for the writer slot, other DBs and
    # after_commit work. A failed competing BEGIN is still a contention sample.
    def observe(_name, start, finish, _id, event)
      return unless event[:name] == "TRANSACTION" && event[:connection].pool.db_config.name == "primary"

      statement = event[:sql]
      if statement.match?(/\ABEGIN IMMEDIATE TRANSACTION\z/i)
        (@begin_times[Thread.current] ||= []) << start
        return unless Thread.current == @owner && !event[:exception]

        raise if @locked
        @locked = finish
        @released = true
        @gate.close
      elsif @locked && Thread.current == @owner && statement.match?(/\A(?:COMMIT|ROLLBACK) TRANSACTION\z/i)
        @windows << [ @locked, finish ]
        @locked = nil
      end
    end
  end
end
