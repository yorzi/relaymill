# frozen_string_literal: true

# Only run from the isolated image harness. The scheduler prepares rows.
# Do not run a worker, register a transport or submit any of those rows.
phase, flag = ARGV
raise unless %w[hold reopen].include?(phase) && %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].include?(flag)
raise unless ENV["RAILS_ENV"] == "production" && Dir.pwd == "/rails" && __dir__ == "/tmp/schedule-check" &&
  File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR")) == "#{__dir__}/stores" &&
  ENV["RELAYMILL_KEY_FILE"] == "#{__dir__}/instance.keys" && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1"

require File.expand_path("config/environment")
raise unless Broadcasts.dispatch_paused? && !ActiveRecord::Base.connection_pool.migration_context.needs_migration?
%w[primary queue cache cable].each do |role|
  db = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: role)
  raise unless File.realpath(db.database) == "#{__dir__}/stores/production_#{role}.sqlite3"
  SQLite3::Database.open(db.database, readonly: true) do |file|
    raise unless file.execute("PRAGMA integrity_check") == [ [ "ok" ] ] && file.execute("PRAGMA foreign_key_check").empty?
  end
end

if phase == "hold"
  raise if Workspace.exists? || User.exists?
  editor = User.create!(email_address: "editor@example.test", password: SecureRandom.hex(20))
  reviewer = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(20))
  workspace = Workspace.create!(name: "Schedule rehearsal")
  workspace.memberships.create!(user: editor, role: "editor")
  workspace.memberships.create!(user: reviewer, role: "viewer", approver: true)
  sender = workspace.configure_ses!(region: "eu-west-1", from_address: "sender@example.test",
    access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
  draft = workspace.broadcasts.create!(name: "News", topic: "letters", channel_type: "email",
    subject: "Test", body_markdown: "Synthetic fixture", scheduled_at: 1.minute.ago, channel_account: sender)
  readers = %w[first second].map do |name|
    contact = workspace.contacts.create!(email: "#{name}@example.test")
    identity = contact.channel_identities.sole
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(recorded_by: editor, granted_at: 1.day.ago,
      address_version: identity.address_version, topic: "letters", source: "Synthetic signup")
    draft.add_recipient!(contact_id: contact.id, identity_id: identity.id)
    identity
  end
  approval = BroadcastApproval.submit!(draft, editor)
  raise "Approval failed" unless approval.decide!(reviewer, "approved") == :ok
  raise "Scheduling failed" unless Broadcasts::Schedule.new(approval).register!(editor) == :ok
  ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
  raise if Broadcasts.dispatch_paused?
  hold = ->(event) { ENV[flag] = "1" if event.payload[:name] == "MarketingPermission Pluck" }
  ActiveSupport::Notifications.subscribed(hold, "sql.active_record") { DispatchScheduledBroadcastsJob.perform_now }
  raise unless Broadcasts.dispatch_paused? && approval.reload.schedule_state == "scheduled" && Delivery.none?
  TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(readers.first, topic: "letters")))
else
  DispatchScheduledBroadcastsJob.perform_now
  approval = BroadcastApproval.sole
  raise unless approval.schedule_state == "scheduled" && Delivery.none?
  ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
  2.times { DispatchScheduledBroadcastsJob.perform_now }
  ids = approval.snapshot.map { |row| row.fetch(1).to_i }
  raise unless ids.size == 2 && approval.reload.schedule_state == "sending"
  raise unless Delivery.order(:contact_id).pluck(:channel_identity_id, :status, :suppression_reason) ==
    [ [ ids.first, "suppressed", "unsubscribed" ], [ ids.last, "claiming", nil ] ]
end
raise unless DeliveryAttempt.none? && SolidQueue::Job.none?
puts "PASS #{phase}"
