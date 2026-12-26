# frozen_string_literal: true

# Run one cell from the Core root with the test assets already built:
#   bundle exec ruby test/performance/broadcast_review.rb 500 fixed
# Repeat with 500, 2000, 5000 and fixed, personalized, letter, article.
# Each invocation uses four new SQLite files. No server, worker, real sender or browser.
#
# Each measured operation opens the gate for three in-process Rails POSTs
# after SQLite grants its first immediate transaction. No sleep in the writer.
# A failed POST or missing write fails the cell after reporting all six rows.
# Check *_contended before claiming that a write actually raced the lock.
# Both claims include the final permission check, timed separately. No
# transport runs. The receipt fixtures use only the local claim.
# Add --page to measure the remaining 48 claims in a 50-row scan after
# the six concurrent cases. No extra competing requests run in this row.
# Use --busy-page for 16 opt-outs, 16 receipts and five more logins.
# Warmup and the six phases already use seven of the 12 logins per minute.
# Withdrawals target the next page. Verify those exact claims after all
# requests finish, with the original approval and audience cache.
# --busy-scan follows the same approval across ten pages. The first
# nine withdraw the first 16 readers of the following page. The first
# five also include one login each. Each invocation uses a fresh store.
# --full-scan covers the complete list. Two withdrawals and two
# receipts per boundary fit the existing limits even at 5,000 readers.
exit 2 unless $PROGRAM_NAME == __FILE__ && RUBY_VERSION == "4.0.10"
page = %w[--page --busy-page --busy-scan --full-scan].include?(ARGV.last) ? ARGV.last : nil
ARGV.pop if page
exit 2 unless ARGV.size == 2 && %w[500 2000 5000].include?(ARGV[0]) && %w[fixed personalized letter article].include?(ARGV[1])
exit 2 unless File.file?("config/application.rb") && File.file?("test/support/signed_notification.rb")

# Never forward request bodies, SQL, server diagnostics or exception messages.
output = STDOUT.dup
output.sync = true
STDOUT.reopen(File::NULL, "w")
STDERR.reopen(File::NULL, "w")
File.umask(0o077)
require "tmpdir"
require "tempfile"
require "securerandom"
require "json"

module ReviewRun
  STREAM_SIZE = 16
  PAGE_LOGINS = 5
  PAGE_SIZE = 50
  Scan = Data.define(:pages, :withdrawals) do
    def probes
      (pages - 1) * withdrawals
    end
  end
  PHASES = %i[submit approve register start claim_first claim_next].freeze
  POSTS = { unsubscribe: 200, receipt: 204, login: 303 }.freeze

  def self.prepare(dir)
    ENV.delete_if { |key, _| key.start_with?("RELAYMILL_", "AWS_") || key.end_with?("DATABASE_URL") }
    %w[SCHEMA SCHEMA_FORMAT RAILS_MASTER_KEY SECRET_KEY_BASE_DUMMY].each { |key| ENV.delete(key) }
    ENV.update("RAILS_ENV" => "test", "RACK_ENV" => "test", "RAILS_MAX_THREADS" => "8",
      "RELAYMILL_STORAGE_DIR" => dir, "RELAYMILL_PAUSE_DISPATCH" => "1", "SECRET_KEY_BASE" => SecureRandom.hex(64),
      "TMPDIR" => dir, "AWS_EC2_METADATA_DISABLED" => "true", "VERBOSE" => "false")
    require File.expand_path("config/application")
    require "webmock"
    WebMock.enable!
    WebMock.disable_net_connect!
    Rails.application.config.logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(nil))
    Rails.application.initialize!
    require "action_dispatch/testing/integration"
    require "nokogiri"
    require File.expand_path("test/support/signed_notification")
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?
    configs = ActiveRecord::Base.configurations.configs_for(env_name: "test")
    raise unless configs.map(&:name).sort == %w[cable cache primary queue]
    configs.each do |config|
      raise unless config.adapter == "sqlite3" && config.database == File.join(dir, "test_#{config.name}.sqlite3")
    end
    ActiveRecord::Tasks::DatabaseTasks.load_schema_current(:ruby, nil, "test")
    raise unless Workspace.none? && DeliveryAttempt.none? && Session.none? && SolidQueue::Job.none?
    ActiveRecord::Base.connection_pool.with_connection do |db|
      raise unless db.select_value("PRAGMA journal_mode") == "wal"
    end
    # Claims durably reserve a local attempt. Do not call the sender or the
    # submission loop, even for the small, separate receipt fixture.
    Broadcasts::MarketingSubmission.define_singleton_method(:submit) { raise "Unexpected submission" }
    RelayMill::Senders::AwsSes.define_singleton_method(:submit_marketing) { |**| raise "Unexpected transport" }
  end

  class Measurement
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
      results.each do |name, rows|
        durations = rows.map { |first, last, _, _| last - first }
        if rows.one? && !actions.fetch(name).is_a?(Array)
          metrics[:"#{name}_ms"] = ms(durations.first)
        else
          metrics[:"#{name}_requests"] = rows.size
          metrics[:"#{name}_max_ms"] = ms(durations.max)
        end
        metrics[:"#{name}_overlap"] = rows.count { |first, last, _, _| @windows.any? { |a, b| first < b && a < last } }
        metrics[:"#{name}_contended"] = rows.count do |_, _, times, _|
          times.any? { |t| @windows.any? { |a, b| a <= t && t < b } }
        end
        metrics[:"#{name}_5xx"] = rows.count { |row| (500..599).cover?(row.last) }
        metrics[:"#{name}_exception"] = rows.count { |row| row.last == 0 }
        metrics[:"#{name}_ok"] = rows.count { |row| row.last == POSTS.fetch(name) }
      end
      if @handoff_time
        metrics.merge!(handoff_ms: ms(@handoff_time), handoff_writer_ms: ms(@handoff_writer))
      end
      metrics
    ensure
      @gate.close
      jobs&.each_value(&:join)
      ActiveSupport::Notifications.unsubscribe(subscription) if subscription
    end

    private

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
    end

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

  class Fixture
    def initialize(size, shape, output)
      @size, @shape, @output = size, shape, output
      @failures = 0
    end

    def run(page: false)
      # Use the same script on the earlier revision, which takes no keyword.
      @options = defined?(Broadcasts::Intent::AudienceDigests) ? { audience_cache: Broadcasts::Intent::AudienceDigests.new } : {}
      setup_workspace
      with_certificate do
        # Rehearse all writers once without contention. Distinct readers in
        # the same workspace are outside the segment under measurement.
        scan = case page
        when "--busy-scan" then Scan.new(10, STREAM_SIZE)
        when "--full-scan" then Scan.new(@size / PAGE_SIZE, 2)
        end
        extra = scan&.probes || (page == "--busy-page" ? STREAM_SIZE : 0)
        probes = prepare_probes(extra)
        stream = probes.pop(extra)
        @phase = :warmup
        actions(*probes.shift).each { |name, action| raise unless action.call == POSTS.fetch(name) }
        raise unless Session.count == 1 && DeliveryReceipt.count == 1 && Suppression.count == 1

        @phase = :seed
        seed_segment
        original = nil
        PHASES.each do |phase|
          @phase = phase
          sample(phase, *probes.shift)
          original = @approval.snapshot.deep_dup if phase == :submit && page == "--full-scan"
        end
        raise unless probes.empty? && Broadcasts.dispatch_paused? && SolidQueue::Job.none?
        raise unless @draft.deliveries.where(status: "unknown").count == 2 &&
          @draft.deliveries.ready_for_submission.count == @size - 2 &&
          DeliveryAttempt.count == PHASES.size + 3 + extra
        if scan
          scan.pages.times do |number|
            finish_page(stream.shift(scan.withdrawals), number: number, scan: scan)
            return false unless @failures.zero?
          end
          raise unless stream.empty?
          check_complete(scan, original) if original
        elsif page
          finish_page(stream)
        end
        check_article if @shape == "article"
      end
      @failures.zero?
    end

    attr_reader :phase

    private

    def setup_workspace
      @workspace = Workspace.create!(name: "Synthetic studio")
      @password = SecureRandom.hex(24)
      @author = User.create!(email_address: "author@example.test", password: @password)
      @reviewer = User.create!(email_address: "review@example.test", password: SecureRandom.hex(24))
      @workspace.memberships.create!(user: @author, role: "editor")
      @workspace.memberships.create!(user: @reviewer, role: "viewer", approver: true)
      @account = @workspace.configure_ses!(region: "eu-west-1", from_address: "studio@example.test",
        access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
      @settings = { enabled: true, workspace_id: @workspace.id, from_address: @account.from_address,
        region: @account.region, channel_revision: @account.updated_at.utc.iso8601(6),
        postal_address: "45 River Lane, Bay City", public_origin: "https://studio.example.test",
        dkim_headers_verified: true, postal_address_verified: true,
        topic_arn: "arn:aws:sns:eu-west-1:123456789012:studio", configuration_set: "studio" }
      Rails.application.config.x.ses_marketing = { "channel_#{@account.id}".to_sym => @settings }
    end

    def readers(count, locale, offset = 0)
      ids = Contact.insert_all!(count.times.map do |index|
        number = offset + index
        { workspace_id: @workspace.id, name: "Reader #{number}", locale: locale, external_id: "#{locale}-#{number}" }
      end, returning: %w[id]).rows.flatten
      targets = ChannelIdentity.insert_all!(ids.map do |id|
        address = "reader#{id}@example.test"
        { contact_id: id, workspace_id: @workspace.id, channel_type: "email", subscribed: true, address: address,
          address_digest: ChannelIdentity.digest_for(@workspace.id, "email", address) }
      end, returning: %w[id]).rows.flatten
      MarketingPermission.insert_all!(targets.map do |id|
        { channel_identity_id: id, address_version: 1, topic: "notes", recorded_by_id: @author.id,
          granted_at: 1.day.ago, source: "Synthetic signup" }
      end)
      targets
    end

    def draft(name, body, segment: nil, format: "plain_text")
      @workspace.broadcasts.create!(name: name, topic: "notes", channel_type: "email", subject: "Studio update",
        body_markdown: body, email_format: format, scheduled_at: 1.minute.ago, channel_account: @account, segment: segment)
    end

    def seed_segment
      (@size / 500).times { |batch| readers(500, "en", 500 * batch) }
      segment = @workspace.segments.create!(name: "English readers", predicate: {
        op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ]
      })
      body = case @shape
      when "fixed" then "Hello reader."
      when "article" then File.read(File.join(__dir__, "studio_article.md"))
      else "Hello {{ contact.name }}."
      end
      format = %w[letter article].include?(@shape) ? "studio_letter" : "plain_text"
      @draft = draft("Studio", body, segment: segment, format: format)
    end

    # Outside the timed phases, check both edges of the first 500-reader
    # slice and the last reader against delivery and the original approval.
    def check_article
      @phase = :check_article
      rows = [ 0, 499, 500, @size - 1 ].uniq.filter_map { |index| @approval.snapshot[index] }
      messages = []
      inputs = Broadcasts::Intent.input_digests(@draft, rows) { |message| messages << message }
      raise unless inputs == @approval.recipient_input_digests.slice(*rows.map(&:first))

      rows.zip(messages) do |(_, identity_id, _), message|
        reader = ChannelIdentity.find(identity_id)
        raise unless message == Broadcasts::EmailMessage.render(@draft, reader)
        raise unless message.html.include?("河岸观察笔记") && message.text.include?(reader.address)
      end
    end

    def prepare_probes(extra)
      other = draft("Receipt fixture", "Synthetic receipt.")
      ChannelIdentity.where(id: readers(PHASES.size + 1 + extra, "zh-CN")).each do |identity|
        other.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id)
      end
      approval = BroadcastApproval.submit!(other, @author)
      raise unless approval.decide!(@reviewer, "approved") == :ok
      schedule = Broadcasts::Schedule.new(approval)
      raise unless schedule.register!(@author) == :ok
      local_claim { schedule.start_if_due!(Time.current) }
      other.deliveries.order(:id).map do |delivery|
        attempt, = local_claim { Broadcasts::SubmitDelivery.new(delivery).claim }
        raise unless attempt&.outcome == "unknown"
        [ ChannelIdentity.find(delivery.channel_identity_id), attempt ]
      end
    end

    def local_claim
      raise unless Rails.env.test? && Broadcasts.dispatch_paused?
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      yield
    ensure
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    end

    def browser
      ActionDispatch::Integration::Session.new(Rails.application).tap do |client|
        client.host! "localhost"
        client.https!
      end
    end

    # Capture the existing signed notification fixture as a Rack request
    # before opening the write window. No request leaves this process.
    def post(path, params:, headers:)
      client = browser
      lambda do
        client.post(path, params: params, headers: headers)
        client.response.status
      end
    end

    def actions(identity, attempt, withdraw: identity, with_login: true)
      @identity, @attempt = identity, attempt
      event = receipt("Delivery")
      event["mail"]["messageId"] = SecureRandom.uuid
      notification = post_notification(event)
      unsubscribe = post("/unsubscribe", params: { token: TopicUnsubscribe.issue(withdraw, topic: "notes"),
        "List-Unsubscribe" => "One-Click" }, headers: {})
      requests = { unsubscribe: unsubscribe, receipt: notification }
      return requests unless with_login

      client = browser
      client.get("/session/new")
      raise unless client.response.status == 200
      token = Nokogiri::HTML(client.response.body).at_css("meta[name='csrf-token']")["content"]
      requests[:login] = lambda do
        client.post("/session", params: { email_address: @author.email_address, password: @password, authenticity_token: token })
        client.response.status
      end
      requests
    end

    def sample(phase, identity, attempt)
      requests = actions(identity, attempt)
      previous = Session.count
      record = Measurement.new.measure(requests) { |measurement| perform(phase, measurement) }
      record[:unsubscribe_written] = identity.reload.topic_opted_out?("notes") ? 1 : 0
      record[:receipt_written] = attempt.delivery_receipts.where(event: "delivered").count
      record[:login_written] = Session.count - previous
      success = POSTS.keys.all? { |name| record[:"#{name}_ok"] == 1 && record[:"#{name}_written"] == 1 }
      @failures += 1 unless success
      @output.puts JSON.generate({ size: @size, shape: @shape, phase: phase }.merge(record))
    end

    def perform(phase, measurement)
      case phase
      when :submit
        @approval = BroadcastApproval.submit!(@draft, @author)
        raise unless @approval.snapshot.size == @size
      when :approve
        raise unless @approval.decide!(@reviewer, "approved") == :ok
      when :register
        @schedule = Broadcasts::Schedule.new(@approval)
        raise unless @schedule.register!(@author) == :ok
      when :start
        local_claim { @schedule.start_if_due!(Time.current) }
        raise unless @approval.reload.schedule_state == "sending"
      when :claim_first, :claim_next
        delivery = @draft.deliveries.ready_for_submission.order(:id).first!
        local_claim { claim_and_check(delivery, measurement) }
      end
    end

    def claim_and_check(delivery, measurement)
      attempt, account, _, consent = Broadcasts::SubmitDelivery.new(delivery, **@options).claim
      raise unless attempt&.outcome == "unknown"
      OutboundCalls.check_transactions!
      measurement.handoff { Broadcasts::MarketingHandoff.allowed?(attempt, account, consent, **@options) }
      OutboundCalls.check_transactions!
    end

    def finish_page(stream, number: 0, scan: nil)
      @phase = scan ? :scan_page : (stream.empty? ? :page : :busy_page)
      # Two readers already have attempts. Later pages begin with the
      # withdrawals we checked at the end of the preceding page.
      covered = number.zero? ? 2 : scan.withdrawals
      count = PAGE_SIZE - covered
      logins = scan ? (number < PAGE_LOGINS ? 1 : 0) : PAGE_LOGINS
      deliveries = @draft.deliveries.ready_for_submission.order(:id).limit(count + stream.size).to_a
      waiting = deliveries.pop(stream.size)
      raise unless deliveries.size == count && waiting.size == stream.size

      # Prebuild independent clients and receipt events outside the timer.
      # Each worker sends its next POST as soon as its previous one returns.
      groups = waiting.zip(stream).map.with_index do |(delivery, (identity, attempt)), index|
        actions(identity, attempt, withdraw: ChannelIdentity.find(delivery.channel_identity_id), with_login: index < logins)
      end
      requests = POSTS.keys.to_h { |name| [ name, groups.filter_map { |set| set[name] } ] }
      requests.delete_if { |_, actions| actions.empty? }
      sessions = Session.count
      started = Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID)
      record = Measurement.new.measure(requests) do |measurement|
        local_claim { deliveries.each { |delivery| claim_and_check(delivery, measurement) } }
      end
      cpu = Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID) - started
      processed = (number + 1) * PAGE_SIZE
      withdrawn = scan ? number * scan.withdrawals : 0
      probes = scan ? scan.probes : stream.size
      raise unless Broadcasts.dispatch_paused? && SolidQueue::Job.none? &&
        @draft.deliveries.where(status: "unknown").count == processed - withdrawn &&
        @draft.deliveries.where(status: "suppressed").count == withdrawn &&
        @draft.deliveries.ready_for_submission.count == @size - processed &&
        DeliveryAttempt.count == PHASES.size + 1 + probes + processed - withdrawn

      record[:page] = number + 1 if scan
      check_withdrawals(record, waiting, stream, sessions, logins, processed) if stream.any?

      @output.puts JSON.generate({ size: @size, shape: @shape, phase: @phase, claims: deliveries.size,
        audience_cache: @options.key?(:audience_cache), thread_cpu_ms: (cpu * 1000).round(3) }.merge(record))
    end

    def check_withdrawals(record, waiting, stream, sessions, logins, processed)
      record[:unsubscribe_written] = waiting.count { |row| ChannelIdentity.find(row.channel_identity_id).topic_opted_out?("notes") }
      record[:receipt_written] = stream.count { |_, attempt| attempt.delivery_receipts.where(event: "delivered").count == 1 }
      record[:login_written] = Session.count - sessions
      complete = POSTS.keys.all? do |name|
        expected = name == :login ? logins : waiting.size
        record[:"#{name}_written"] == expected &&
          %w[requests ok].all? { |metric| record.fetch(:"#{name}_#{metric}", 0) == expected }
      end
      unless complete
        @failures += 1
        return
      end

      # Outside the timed row, reuse the original cache. The next reader's
      # current permission must still be checked after the first 50 claims.
      before = DeliveryAttempt.count
      local_claim do
        waiting.each do |delivery|
          raise if Broadcasts::SubmitDelivery.new(delivery, **@options).claim
          raise unless delivery.reload.status == "suppressed" && delivery.suppression_reason == "unsubscribed"
        end
      end
      raise unless Broadcasts.dispatch_paused? && SolidQueue::Job.none? && DeliveryAttempt.count == before &&
        DeliveryAttempt.where(delivery: waiting).none? && @approval.reload.status == "approved" &&
        @draft.deliveries.ready_for_submission.count == @size - processed - waiting.size
      record[:suppressed_without_attempt] = waiting.size
    end

    # Reconcile the original list with each delivery and attempt, including
    # the final page. A duplicate or swapped attempt can preserve the totals.
    def check_complete(scan, original)
      @phase = :complete
      raise unless original.size == @size && @approval.reload.status == "approved" && @approval.snapshot == original

      digests = ChannelIdentity.where(workspace_id: @workspace.id).pluck(:id, :address_digest).to_h
      deliveries = @draft.deliveries.where(broadcast_approval_id: @approval.id)
      rows = deliveries.left_joins(:delivery_attempts).order("deliveries.id").pluck(
        :contact_id, :channel_identity_id, :address_version, :status, :suppression_reason,
        "delivery_attempts.id", "delivery_attempts.outcome", "delivery_attempts.address_digest"
      )
      raise unless rows.size == @size && @draft.deliveries.count == @size

      rows.each_with_index do |(contact, identity, version, status, reason, attempt, outcome, digest), index|
        raise unless [ contact, identity, version ].map(&:to_s) == original[index]

        if index >= PAGE_SIZE && index % PAGE_SIZE < scan.withdrawals
          raise unless status == "suppressed" && reason == "unsubscribed" && !attempt
        else
          raise unless status == "unknown" && reason.nil? && attempt && outcome == "unknown" && digest == digests.fetch(identity)
        end
      end
      @output.puts JSON.generate(size: @size, shape: @shape, phase: @phase, checked: rows.size,
        attempts: @size - scan.probes, suppressed_without_attempt: scan.probes)
    end
  end
end

phase = :prepare
ok = false
begin
  Dir.mktmpdir("relaymill-review-") do |dir|
    ReviewRun.prepare(dir)
    ReviewRun::Fixture.include(SignedNotification)
    phase = :fixtures
    fixture = ReviewRun::Fixture.new(Integer(ARGV[0]), ARGV[1], output)
    ok = fixture.run(page: page)
  ensure
    phase = fixture.phase if fixture&.phase
    ActiveRecord::Base.connection_handler.clear_all_connections! if defined?(ActiveRecord::Base)
  end
rescue StandardError, LoadError
  ok = false
  output.puts JSON.generate(phase: phase, aborted: 1)
end
exit(ok ? 0 : 1)
