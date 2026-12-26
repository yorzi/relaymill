# frozen_string_literal: true

require "socket"
require "timeout"

# Boot a clean Rails process for each scanner. Test encryption settings travel
# over a private socket, never through the command line or a fixture file.
class SubmissionWorker
  INTERRUPTED = 42

  def self.open(account, settings, script: __FILE__)
    raise unless Rails.env.test?
    parent, child = UNIXSocket.pair
    env = { "RAILS_ENV" => "test", "DISABLE_BOOTSNAP" => "1" }
    pid = Process.spawn(env, RbConfig.ruby, script, 3 => child,
      in: File::NULL, out: File::NULL, err: File::NULL)
    child.close
    process = Process.detach(pid)
    keys = %i[primary_key deterministic_key key_derivation_salt].index_with { |key| ActiveRecord::Encryption.config.public_send(key) }
    parent.puts JSON.generate([ account.id, settings, keys ])
    yield new(parent, process)
  ensure
    child&.close
    parent&.close
    if process && !process.join(2)
      Process.kill("KILL", pid)
      process.join
    end
  end

  def initialize(socket, process)
    @socket = socket
    @process = process
  end

  def wait_for(message)
    raise "Submission worker stopped before #{message}" unless Timeout.timeout(30) { @socket.gets(128) } == "#{message}\n"
  end

  def release(command)
    @socket.puts(command)
  end

  def finish(command)
    release(command)
    expected = command == :interrupt ? INTERRUPTED : 0
    raise "Unexpected submission worker exit" unless @process.join(15) && @process.value.exitstatus == expected
  end

  def self.configure(socket)
    account_id, settings, keys = JSON.parse(socket.gets(16_384))
    ActiveRecord::Encryption.configure(**keys.symbolize_keys)
    Rails.application.config.x.ses_marketing = { "channel_#{account_id}".to_sym => settings.symbolize_keys }
    raise unless Delivery.ready_for_submission.distinct.pluck(:channel_account_id) == [ account_id ]
  end

  def self.run(socket)
    configure(socket)
    # Stop both readers after the same first SELECT, before either can claim.
    page = false
    observe = lambda do |*, event|
      next unless event[:name] == "Delivery Load" && event[:sql].include?('"deliveries"."status"')
      raise "Unexpected second page" if page
      page = true
      socket.puts("page")
      raise unless socket.gets(32) == "claim\n"
    end

    calls = 0
    WebMock.stub_request(:post, "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails").to_return do |request|
      raise unless page && (calls += 1) == 1
      payload = JSON.parse(request.body)
      tags = payload.fetch("EmailTags")
      reference = tags.find { |tag| tag["Name"] == "relaymill_attempt" }.fetch("Value")
      attempt = DeliveryAttempt.find_by!(reference: reference)
      address = ChannelIdentity.find(attempt.delivery.channel_identity_id).address
      raise unless payload.dig("Destination", "ToAddresses") == [ address ]
      raise unless attempt.delivery.status == "unknown" && attempt.responded_at.nil?
      socket.puts("attempt #{attempt.delivery_id}")
      case socket.gets(32)
      when "interrupt\n"
        # Lose the worker after the durable claim, with no recorded response.
        Process.exit!(INTERRUPTED)
      when "accept_and_pause\n"
        ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
        { body: { MessageId: "accepted-#{attempt.id}" }.to_json }
      else
        raise "Unknown test action"
      end
    end
    ActiveSupport::Notifications.subscribed(observe, "sql.active_record") do
      2.times { SubmitMarketingDeliveriesJob.perform_now }
    end
    raise unless calls == 1 && Broadcasts.dispatch_paused?
  end
end

if $PROGRAM_NAME == __FILE__
  abort unless ENV["RAILS_ENV"] == "test"
  socket = UNIXSocket.for_fd(3)
  require "webmock"
  WebMock.enable!
  WebMock.disable_net_connect!
  require_relative "../../config/environment"
  SubmissionWorker.run(socket)
end
