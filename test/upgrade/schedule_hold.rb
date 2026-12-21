# frozen_string_literal: true

# Only the optional submission probe runs a worker, with the sender replaced.
phase, flag, mode = ARGV
delivery_review = mode == "delivery"
scope_review = mode == "scopes"
consent_review = scope_review || mode == "consent"
withdrawal_review = consent_review || mode == "withdrawal"
mode = "schedule" if withdrawal_review
mode = "submission" if delivery_review
raise unless %w[schedule submission].include?(mode) && %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].include?(flag)
raise unless %w[hold reopen].include?(phase) || (withdrawal_review && phase == "withdraw") ||
  (consent_review && phase == "revoke") ||
  (mode == "submission" && %w[insert commit review].include?(phase))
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

if mode == "submission"
  require_relative "submission_hold"
  SubmissionHold.configure(ChannelAccount.sole) unless phase == "hold"
end

# Use an ordinary sign-in in the disconnected image. The viewer has no
# personal grants, but the workspace already has an approved schedule.
def check_access(workspace, reviewer, password, approval, reviewing)
  require "action_dispatch/testing/integration"

  client = ActionDispatch::Integration::Session.new(Rails.application)
  client.host! "localhost"
  client.https!
  csrf = -> { Nokogiri::HTML5(client.response.body).at_css("meta[name=csrf-token]")["content"] }
  client.get "/session/new"
  client.post "/session", params: { email_address: reviewer.email_address, password:, authenticity_token: csrf.call }
  raise unless client.response.redirect? && Session.sole.user_id == reviewer.id

  paths = Rails.application.routes.url_helpers
  guide = paths.workspace_guide_path(workspace)
  access = paths.workspace_mcp_tokens_path(workspace)
  schedule = paths.workspace_broadcast_approval_path(workspace, approval.broadcast_id, approval)
  account = reviewer.locale
  read = lambda do |path, **query|
    client.get path, params: query
    raise unless client.response.successful?
    exit 16 unless client.response.headers["Cache-Control"] == "no-store"
    Nokogiri::HTML5(client.response.body)
  end
  check_guide = lambda do |page, language|
    raise unless page.at_css("main")["lang"] == language
    raise unless page.css("#scheduled-broadcasts li a").map { |link| link["href"] } == [ schedule ]
    links = page.css("#restore-checks a").map { |link| link["href"] }
    raise unless links == (reviewing ? [ "#{access}#restore-grants" ] : [])
  end
  %w[en zh-CN].each do |language|
    guide_page = read.call(guide, locale: language)
    check_guide.call(guide_page, language)
    raise unless guide_page.css("#guide-language").size == (language == account ? 0 : 1)
  end
  page = read.call(access)
  raise unless page.at_css("html")["lang"] == account && page.css("#restore-grants").one? == reviewing
  links = page.css("#schedule-reminder a").map { |link| link["href"] }
  raise unless links == (reviewing ? [ "#{guide}#scheduled-broadcasts" ] : [])
  if reviewing
    returned = read.call(links.sole.split("#").first)
    check_guide.call(returned, account)
    raise if returned.at_css("#guide-language")
  end
  raise unless reviewer.reload.locale == account
  client.delete "/session", params: { authenticity_token: csrf.call }
  raise unless client.response.redirect? && Session.none? && McpToken.none? && approval.reload.schedule_state == "scheduled"
end

if phase == "hold"
  raise if Workspace.exists? || User.exists?
  editor = User.create!(email_address: "editor@example.test", password: SecureRandom.hex(20))
  password = SecureRandom.hex(20)
  reviewer = User.create!(email_address: "reviewer@example.test", password:)
  InstanceBootstrap.create!(id: 1, operator: editor, expires_at: Time.current) if delivery_review || withdrawal_review
  workspace = Workspace.create!(name: "Schedule rehearsal")
  workspace.memberships.create!(user: editor, role: "editor")
  workspace.memberships.create!(user: reviewer, role: "viewer", approver: true)
  sender = workspace.configure_ses!(region: "eu-west-1", from_address: "sender@example.test",
    access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
  SubmissionHold.configure(sender) if mode == "submission"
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
  if consent_review
    TrackingConsent.create!(marketing_permission: readers.last.marketing_permissions.sole, recorded_by: editor,
      source: "Synthetic tracking", granted_at: 1.hour.ago, retain_until: 1.day.from_now)
  end
  approval = BroadcastApproval.submit!(draft, editor)
  raise "Approval failed" unless approval.decide!(reviewer, "approved") == :ok
  raise "Scheduling failed" unless Broadcasts::Schedule.new(approval).register!(editor) == :ok
  ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
  raise if Broadcasts.dispatch_paused?
  hold = ->(event) { ENV[flag] = "1" if event.payload[:name] == "MarketingPermission Pluck" }
  ActiveSupport::Notifications.subscribed(hold, "sql.active_record") { DispatchScheduledBroadcastsJob.perform_now }
  raise unless Broadcasts.dispatch_paused? && approval.reload.schedule_state == "scheduled" && Delivery.none?
  check_access(workspace, reviewer, password, approval, flag == "RELAYMILL_RESTORE_REVIEW") if scope_review
  TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(readers.first, topic: "letters"))) unless withdrawal_review
elsif phase == "revoke"
  consent = TrackingConsent.sole
  2.times { consent.revoke!(InstanceBootstrap.sole.operator) }
  raise unless consent.reload.revoked_at && MarketingPermission.count == 2
  raise unless Broadcasts.dispatch_paused? && Delivery.none? && Suppression.none? && ContactTopicOptOut.none?
elsif phase == "withdraw"
  raise unless Delivery.none? && Suppression.none? && ContactTopicOptOut.none?
  reader = ChannelIdentity.find(BroadcastApproval.sole.snapshot.first.fetch(1))
  target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(reader, topic: "letters"))
  2.times { TopicUnsubscribe.record!(target) }
  raise unless Broadcasts.dispatch_paused? && Delivery.none? && Suppression.one? && ContactTopicOptOut.one?
elsif phase == "reopen"
  if consent_review
    raise unless TrackingConsent.sole.revoked_at && TrackingConsent.active_at(Time.current).none? && MarketingPermission.count == 2
  end
  DispatchScheduledBroadcastsJob.perform_now
  approval = BroadcastApproval.sole
  raise unless approval.schedule_state == "scheduled" && Delivery.none?
  ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
  2.times { DispatchScheduledBroadcastsJob.perform_now }
  ids = approval.snapshot.map { |row| row.fetch(1).to_i }
  raise unless ids.size == 2 && approval.reload.schedule_state == "sending"
  raise unless Delivery.order(:contact_id).pluck(:channel_identity_id, :status, :suppression_reason) ==
    [ [ ids.first, "suppressed", "unsubscribed" ], [ ids.last, "claiming", nil ] ]
else
  SubmissionHold.check(phase, flag)
end
raise if %w[hold revoke withdraw reopen insert].include?(phase) && DeliveryAttempt.exists?
raise if SolidQueue::Job.exists?
puts "PASS #{phase}"
