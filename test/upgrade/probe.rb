# frozen_string_literal: true

# Child of bin/test-upgrade. The checkout and all databases must be disposable.
phase = ARGV.fetch(0)
store = File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR"))
root = File.dirname(store)
packaged = ENV["RAILS_ENV"] == "production"
if packaged
  abort "Isolated preview required" unless store == "/tmp/upgrade/live" && __dir__ == "/tmp/upgrade" &&
    ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && %w[upgrade restart].include?(phase)
else
  abort "Isolated test host required" unless ENV["RAILS_ENV"] == "test" &&
    File.basename(root).start_with?("relaymill-upgrade-") && File.dirname(Dir.pwd) == root
end

require File.expand_path("config/application")
unless packaged
  require "webmock"
  WebMock.enable!
  WebMock.disable_net_connect!
  keys = JSON.parse($stdin.read)
  Rails.application.config.secret_key_base = keys.delete("secret_key_base")
end
Rails.application.initialize!
ActiveRecord::Encryption.configure(**keys.symbolize_keys) unless packaged
raise "Dispatch active" if packaged && !Broadcasts.dispatch_paused?

%w[primary queue cache cable].each do |role|
  config = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: role)
  raise "Unexpected #{role} store" unless File.realpath(config.database) == File.join(store, "#{Rails.env}_#{role}.sqlite3")
  SQLite3::Database.open(config.database, readonly: true) do |db|
    raise "Invalid #{role} database" unless db.execute("PRAGMA integrity_check") == [ [ "ok" ] ] &&
      db.execute("PRAGMA foreign_key_check").empty?
    if db.get_first_value("SELECT 1 FROM sqlite_master WHERE type = 'table' AND lower(name) GLOB 'active_storage_*'")
      raise "Attachment schema needs a separate recovery drill"
    end
  end
end

def seed_legacy_broadcast
  editor = InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "editor@example.test",
    password: SecureRandom.hex(16), workspace_name: "Upgrade rehearsal")
  workspace = Workspace.sole
  reviewer = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(16))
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
  TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(readers.last, topic: "letters")))
  DispatchScheduledBroadcastsJob.perform_now
  DispatchScheduledBroadcastsJob.perform_later
end

seed_legacy_broadcast if phase == "seed"
upgraded = %w[upgrade restart].include?(phase)
connection = ActiveRecord::Base.connection
raise "Migrations pending" if ActiveRecord::Base.connection_pool.migration_context.needs_migration?
%w[contact_deletions delivery_attempts delivery_receipts draft_proposals mcp_tokens].each do |table|
  raise "Wrong schema for #{table}" unless connection.table_exists?(table) == upgraded
end
raise "Bootstrap reopened" unless InstanceBootstrap.sole.operator_id?
raise "Missing contacts" unless Contact.count == 2
if phase == "upgrade"
  retired = Workspace.sole.contacts.create!(email: "retired@example.test")
  retired.destroy!
end
if upgraded
  deletion = ContactDeletion.sole
  raise "Missing deletion evidence" unless deletion.workspace_id == Workspace.sole.id &&
    deletion.fingerprint.size == 64 && !Contact.exists?(deletion.contact_id)
end
%w[first second].each do |name|
  contact = Contact.find_by!(email: "#{name}@example.test")
  identity = contact.channel_identities.sole
  raise "Unreadable encrypted address" unless identity.address == contact.email && contact.encrypted_attribute?(:email)
  raise "Incorrect permission source" unless identity.marketing_permissions.sole.source == "Synthetic signup"
  expected = (name == "second" || phase == "restart") ? :unsubscribed : :permission_recorded
  raise "Permission changed" unless identity.recipient_status(topic: "letters", version: identity.address_version) == expected
end
raise "Approval lost" unless BroadcastApproval.sole.schedule_state == "sending"
expected_jobs = phase == "rollback" ? [] : [ "DispatchScheduledBroadcastsJob" ]
raise "Unexpected pending work" unless SolidQueue::Job.pluck(:class_name) == expected_jobs
if upgraded
  raise "Legacy claim became sendable" if Delivery.where(marketing: true).exists? || Delivery.ready_for_submission.exists?
  SubmitMarketingDeliveriesJob.perform_now
  raise "Unexpected delivery attempt" if DeliveryAttempt.exists? || DeliveryReceipt.exists?
end
if %w[upgrade rollback].include?(phase)
  identity = Contact.find_by!(email: "first@example.test").channel_identities.sole
  if phase == "upgrade"
    token = TopicUnsubscribe.issue(identity, topic: "letters")
    IO.open(3, "w") { |pipe| pipe.write(token) }
  else
    token = IO.open(3, "r", &:read)
  end
  target = TopicUnsubscribe.resolve(token)
  raise "Unusable post-snapshot unsubscribe" unless target
  2.times { TopicUnsubscribe.record!(target) }
  raise "Unsubscribe lost or duplicated" unless identity.topic_opted_out?("letters") &&
    ContactTopicOptOut.count == 2 && Suppression.count == 2
end
expected = [ [ "claiming", nil ], [ "suppressed", "unsubscribed" ] ]
raise "Delivery history changed" unless Delivery.order(:contact_id).pluck(:status, :suppression_reason) == expected
raise "Unexpected HTTP request" unless packaged || WebMock::RequestRegistry.instance.requested_signatures.hash.empty?
if phase == "seed"
  connection.raw_connection.execute("VACUUM INTO ?", [ File.join(root, "snapshot.sqlite3") ])
end
# Only inspect the disposable storage root. New durable files need their own
# frozen inventory and restore check before this drill can claim coverage.
raise "Review attachment storage before rollback" if defined?(ActiveStorage::Engine) || ApplicationRecord.respond_to?(:has_one_attached)
Dir.each_child(store) do |name|
  path = File.join(store, name)
  database = /\A#{Rails.env}_(primary|queue|cache|cable)\.sqlite3(?:-wal|-shm|-journal)?\z/.match?(name)
  log = Rails.env.test? && name == "test.log"
  raise "Unexpected entry in temporary storage" unless (database || log) && File.lstat(path).file?
end
network = packaged ? "isolated container, dispatch paused" : "zero HTTP"
puts "#{phase}: four stores checked, no attachment store, two encrypted contacts, #{Suppression.count} opt-outs, #{SolidQueue::Job.count} queued, #{network}"
