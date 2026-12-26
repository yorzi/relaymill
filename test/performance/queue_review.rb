# frozen_string_literal: true

require_relative "../support/submission_worker"
require_relative "broadcast_measurement"

module ReviewRun
  # A real queue claim in a separate Rails process. No browser, listening
  # socket or sender connection. Only aggregate results reach the report.
  class QueueWorker < SubmissionWorker
    QUEUE = "broadcast-review"

    def read_measurement
      JSON.parse(Timeout.timeout(60) { @socket.gets(2_097_152) }, symbolize_names: true)
    end

    def self.run(socket)
      configure(socket)
      raise unless Broadcasts.dispatch_paused?
      ids = Delivery.ready_for_submission.order(:id).ids
      raise unless [ 500, 2_000, 5_000 ].include?(ids.size)

      calls = []
      RelayMill::Senders::AwsSes.define_singleton_method(:submit_marketing) do |account:, payload:|
        OutboundCalls.check_transactions!
        tag = payload.fetch(:email_tags).sole
        attempt = DeliveryAttempt.find_by!(reference: tag.fetch(:value))
        delivery = attempt.delivery
        identity = ChannelIdentity.find(delivery.channel_identity_id)
        raise unless account.id == delivery.channel_account_id && payload.dig(:destination, :to_addresses) == [ identity.address ]
        raise unless attempt.outcome == "unknown" && delivery.status == "unknown" && !attempt.responded_at

        calls << delivery.id
        [ "provider_accepted", "fixture-#{attempt.id}" ]
      end

      # Let the parent withdraw the first permission after commit, before
      # handoff. On subsequent pages notify it without stopping the scan.
      marks = {}
      ids.each_slice(50).with_index do |rows, page|
        marks[rows.fetch(page.zero? ? 0 : 1)] = page
      end
      DeliveryAttempt.after_create_commit do |row|
        page = marks.delete(row.delivery_id)
        next unless page

        OutboundCalls.check_transactions!
        socket.puts("page #{page}")
        raise if page.zero? && socket.gets(32) != "continue\n"
      end

      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      measurement = Measurement.new
      metrics = measurement.measure({}) { perform_tick }
      raise unless marks.empty? && calls == ids.each_slice(50).flat_map { |rows| rows.drop(1) }
      socket.puts JSON.generate([ metrics, measurement.windows ])

      # A new arrival must survive each kind of hold, then run exactly once.
      tail = Delivery.ready_for_submission.sole
      raise unless tail.id > ids.last
      %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].each do |flag|
        raise unless socket.gets(32) == "hold\n"
        ENV[flag] = "1"
        perform_tick
        ENV[flag] = "0"
        raise unless tail.reload.status == "claiming" && tail.delivery_attempts.none?
        socket.puts("held")
      end
      2.times do
        raise unless socket.gets(32) == "resume\n"
        perform_tick
        raise unless Delivery.ready_for_submission.none? && calls.last == tail.id && calls.size == ids.size - ids.size / 50 + 1
        socket.puts("done")
      end
      raise unless socket.gets(32) == "close\n"
    end

    def self.perform_tick
      execution = SolidQueue::ReadyExecution.claim([ QUEUE ], 1, nil).sole
      execution.perform
      raise unless SolidQueue::FailedExecution.none? && SolidQueue::ClaimedExecution.none?
    end
  end

  module QueueReview
    private

    def run_queue_scan
      @phase = :setup_queue
      pages = @size / PAGE_SIZE
      probes = prepare_probes(pages - 1)
      seed_segment
      perform(:submit, nil)
      original = @approval.snapshot.deep_dup
      %i[approve register start].each { |stage| perform(stage, nil) }
      check_article if @shape == "article"
      identities = @draft.deliveries.order(:id).pluck(:channel_identity_id)
      raise unless identities.size == @size && Delivery.ready_for_submission.count == @size

      tail = prepare_arrival(ChannelIdentity.find(identities.last))
      @task = SolidQueue::RecurringTask.from_configuration(QueueWorker::QUEUE, class: SubmitMarketingDeliveriesJob.name,
        queue: QueueWorker::QUEUE, args: [], schedule: "every minute")
      @time = Time.current.beginning_of_minute
      raise unless tick

      @phase = :queue_scan
      report = QueueWorker.open(@account, @settings, script: __FILE__) do |worker|
        worker.wait_for("page 0")
        first = @draft.deliveries.order(:id).first!
        raise unless first.status == "unknown" && first.delivery_attempts.sole.outcome == "unknown"
        raise unless opt_out(ChannelIdentity.find(identities.first)).call == POSTS[:unsubscribe]
        local_claim { tail.start_if_due!(Time.current) }
        raise unless @arrival.deliveries.ready_for_submission.one?
        worker.release(:continue)

        metrics = compete(worker, probes, identities)
        @phase = :queue_check
        check_queue_rows(original)
        raise unless Delivery.ready_for_submission.sole == @arrival.deliveries.sole
        raise unless SolidQueue::BlockedExecution.none? && SolidQueue::ReadyExecution.none?
        2.times { follow_up(worker, :hold, "held") }
        2.times { follow_up(worker, :resume, "done") }
        worker.finish(:close)
        metrics
      end
      check_queue_rows(original)
      raise unless @arrival.deliveries.sole.delivery_attempts.sole.outcome == "provider_accepted" &&
        Delivery.ready_for_submission.none? && Broadcasts.dispatch_paused?
      @output.puts JSON.generate({ size: @size, shape: @shape, phase: :queue_scan, accepted: @size - pages,
        unknown: 1, suppressed_without_attempt: pages - 1, discarded_ticks: pages - 1, held_ticks: 2,
        arrival_accepted: 1, empty_rescans: 1 }.merge(report))
      true
    end

    def tick
      @time += 1.minute
      @task.enqueue(at: @time).successfully_enqueued?
    end

    def follow_up(worker, command, response)
      raise unless tick
      worker.release(command)
      worker.wait_for(response)
    end

    def prepare_arrival(identity)
      @arrival = draft("Next tick", "A later message.")
      @arrival.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id)
      review = BroadcastApproval.submit!(@arrival, @author)
      raise unless review.decide!(@reviewer, "approved") == :ok
      schedule = Broadcasts::Schedule.new(review)
      raise unless schedule.register!(@author) == :ok
      schedule
    end

    def compete(worker, probes, identities)
      requests = POSTS.keys.index_with { [] }
      timer = Measurement.new
      timer.measure({}) do
        probes.each_with_index do |(identity, attempt), index|
          worker.wait_for("page #{index}") if index.positive?
          raise if tick
          reader = ChannelIdentity.find(identities.fetch((index + 1) * PAGE_SIZE))
          actions(identity, attempt, withdraw: reader, with_login: index < PAGE_LOGINS).each do |name, action|
            row = timer.time_request(action)
            raise unless row.last == POSTS.fetch(name)
            requests.fetch(name) << row
          end
          raise unless reader.reload.topic_opted_out?("notes") && attempt.delivery_receipts.where(event: "delivered").one?
        end
      end
      worker.wait_for("page #{probes.size}")
      metrics, windows = worker.read_measurement
      raise unless Session.count == PAGE_LOGINS && DeliveryReceipt.count == probes.size && windows.size == metrics.fetch(:transactions)
      metrics.merge(timer.request_metrics(requests, windows))
    end

    def check_queue_rows(original)
      raise unless @approval.reload.status == "approved" && @approval.snapshot == original

      rows = @draft.deliveries.left_joins(:delivery_attempts).order("deliveries.id").pluck(
        :contact_id, :channel_identity_id, :address_version, :status, :suppression_reason,
        "delivery_attempts.id", "delivery_attempts.outcome", "delivery_attempts.responded_at"
      )
      raise unless rows.size == @size && @draft.deliveries.count == @size

      rows.each_with_index do |(contact, identity, version, status, reason, attempt, outcome, response), index|
        raise unless original[index] == [ contact, identity, version ].map(&:to_s)
        if index.zero?
          raise unless attempt && !response && status == "unknown" && outcome == "unknown"
        elsif (index % PAGE_SIZE).zero?
          raise unless !attempt && status == "suppressed" && reason == "unsubscribed"
        else
          raise unless attempt && response && status == "provider_accepted" && outcome == "provider_accepted"
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort unless ENV["RAILS_ENV"] == "test" && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1"
  socket = UNIXSocket.for_fd(3)
  require "webmock"
  WebMock.enable!
  WebMock.disable_net_connect!
  require_relative "../../config/application"
  Rails.application.config.logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(nil))
  Rails.application.initialize!
  ReviewRun::QueueWorker.run(socket)
end
