# frozen_string_literal: true

phase, flag = ARGV
abort "Expected a paused, disposable image" unless ARGV.size == 2 && %w[hold reopen].include?(phase) &&
  %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].include?(flag) &&
  ENV["RAILS_ENV"] == "production" && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" &&
  __dir__ == "/tmp/due-drill" && Dir.pwd == "/rails" &&
  File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR")) == "/tmp/due-drill/stores" &&
  ENV["RELAYMILL_KEY_FILE"] == "/tmp/due-drill/instance.keys"

require File.expand_path("config/environment")
require "active_support/testing/time_helpers"
require_relative "sequence_fixture"

raise unless Broadcasts.dispatch_paused?
%w[primary queue cache cable].each do |role|
  db = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: role)
  raise unless File.realpath(db.database) == "/tmp/due-drill/stores/production_#{role}.sqlite3"
end

class DispatchDueDrill
  include ActiveSupport::Testing::TimeHelpers
  include SequenceFixture

  QUEUE = "due-drill"
  SCANS = [ DispatchScheduledBroadcastsJob, DispatchSequenceStepsJob ].freeze

  def hold(flag)
    raise if User.exists? || Workspace.exists?
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    user = User.create!(email_address: "operator@example.test", password: SecureRandom.hex(20))
    workspace = Workspace.create!(name: "Due work")
    workspace.memberships.create!(user: user, role: "admin", approver: true)
    # Three older synthetic acknowledgments supply the source events.
    setup_audience(workspace, user)
    sequence = workspace.sequences.create!(name: "Welcome")
    version = SequenceVersion.submit!(sequence, user, attributes: @fields,
      steps: [ @steps.first.merge(expires_minutes: 15) ])
    raise unless version.decide!(user, "approved") == :ok

    travel_to 1.minute.from_now
    @attempts.first(2).each { |attempt| raise unless record_event(attempt) }
    travel 6.minutes
    raise unless sequence.enrollments.where(status: "running", due_at: ..Time.current).count == 2
    issue = workspace.broadcasts.create!(name: "Due", topic: "news", channel_type: "email",
      channel_account: @account, subject: "News", body_markdown: "Notes", scheduled_at: 1.minute.ago)
    @readers.first(2).each { |r| issue.add_recipient!(contact_id: r.contact_id, identity_id: r.id) }
    approval = BroadcastApproval.submit!(issue, user)
    raise unless approval.decide!(user, "approved") == :ok && Broadcasts::Schedule.new(approval).register!(user) == :ok

    owners = claim_scans
    30.times { SCANS.each { |scan| scan.set(queue: QUEUE).perform_later } }
    raise unless SolidQueue::Job.where(queue_name: QUEUE).count == 2
    ENV[flag] = "1"
    raise unless Broadcasts.dispatch_paused?
    owners.each(&:perform)
    raise unless issue.deliveries.empty? && approval.reload.schedule_state == "scheduled"
    raise unless sequence.enrollments.open_records.count == 2
  end

  def reopen(flag)
    ENV[flag] = "1"
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0" if flag == "RELAYMILL_RESTORE_REVIEW"
    raise unless Broadcasts.dispatch_paused?
    entries = Sequence.sole.enrollments.order(:id).to_a
    issue = Broadcast.find_by!(name: "Due")
    raise unless entries.size == 2 && entries.all? { |entry| entry.status == "running" }
    raise unless issue.deliveries.empty? && DeliveryAttempt.count == 3
    original = DeliveryAttempt.order(:id).map(&:attributes)

    # Cross the deadline while the second reader still has permission.
    travel_to entries.last.occurred_at + 16.minutes
    %w[news welcome].each do |topic|
      token = TopicUnsubscribe.issue(entries.first.identity, topic: topic)
      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(token), token: token)
    end
    raise unless entries.first.reload.reason == "suppressed" && entries.last.reload.status == "running"
    ENV[flag] = "0"
    raise if Broadcasts.dispatch_paused?
    2.times { claim_scans.each(&:perform) }
    raise unless entries.map { |entry| entry.reload.reason } == %w[suppressed step_expired]
    raise unless entries.all? { |entry| entry.status == "stopped" && entry.deliveries.empty? }
    raise unless issue.deliveries.order(:channel_identity_id).pluck(:channel_identity_id, :status, :suppression_reason) ==
      [ [ entries.first.channel_identity_id, "suppressed", "unsubscribed" ], [ entries.last.channel_identity_id, "claiming", nil ] ]
    raise unless DeliveryAttempt.order(:id).map(&:attributes) == original
  end

  private

  def claim_scans
    SCANS.each { |scan| raise unless scan.set(queue: QUEUE).perform_later }
    owners = SolidQueue::ReadyExecution.claim([ QUEUE ], 2, nil)
    raise unless owners.map { |owner| owner.job.class_name }.sort == SCANS.map(&:name).sort
    owners
  end
end

# Recreate the same synthetic sender profile in the new Rails process.
if phase == "reopen"
  require_relative "submission_hold"
  SubmissionHold.configure(ChannelAccount.sole)
end

calls = 0
RelayMill::Senders::AwsSes.define_singleton_method(:submit_marketing) do |**|
  calls += 1
  raise "Unexpected submission"
end
drill = DispatchDueDrill.new
phase == "hold" ? drill.hold(flag) : drill.reopen(flag)
raise unless calls.zero? && DeliveryAttempt.count == 3 && SolidQueue::FailedExecution.none?
raise if SolidQueue::Job.where(queue_name: DispatchDueDrill::QUEUE, finished_at: nil).exists?
IO.new(3, "w").puts "#{phase} #{flag}"
