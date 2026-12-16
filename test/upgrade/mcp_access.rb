# frozen_string_literal: true

# Synthetic model records only. Never open an existing installation or start a listener.
phase = ARGV.fetch(0)
store = File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR"))
raise unless %w[seed upgrade restart fallback reconciled].include?(phase) && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1"
packaged = ENV["RAILS_ENV"] == "production"
if packaged
  raise unless __dir__ == "/tmp/access" && store == "/tmp/access/stores" &&
    ENV["RELAYMILL_KEY_FILE"] == "/tmp/access/instance.keys"
else
  raise unless ENV["RAILS_ENV"] == "test" && File.basename(File.dirname(store)).start_with?("relaymill-access-") &&
    File.basename(store) == (%w[fallback reconciled].include?(phase) ? "fallback" : "live")
end

require File.expand_path("config/environment")
unless packaged
  require "webmock"
  WebMock.enable!
  WebMock.disable_net_connect!
end
raise unless Rails.env == ENV.fetch("RAILS_ENV") && Broadcasts.dispatch_paused? &&
  !ActiveRecord::Base.connection_pool.migration_context.needs_migration?
%w[primary queue cache cable].each do |role|
  config = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: role)
  raise unless File.realpath(config.database) == File.join(store, "#{Rails.env}_#{role}.sqlite3")

  SQLite3::Database.open(config.database, readonly: true) do |db|
    raise unless db.execute("PRAGMA integrity_check") == [ [ "ok" ] ] && db.execute("PRAGMA foreign_key_check").empty?
  end
end

if phase == "seed"
  issuer = ENV.fetch("RELAYMILL_MCP_ORIGIN")
  callback = "http://127.0.0.1:43210/return"
  user = User.create!(email_address: "member@example.test", password: SecureRandom.hex(24))
  user.sessions.create!
  member = Workspace.create!(name: "Access review").memberships.create!(user: user, role: "editor")
  McpToken.issue!(member, writable: true)
  client = Doorkeeper::Application.create!(issuer: issuer, confidential: false, name: "Rehearsal",
    redirect_uri: callback, scopes: "mcp:read mcp:write")
  fields = { application_id: client.id, resource_owner_id: user.id, workspace_id: member.workspace_id,
    membership_id: member.id, scopes: client.scopes.to_s, resource: "#{issuer}/mcp", expires_in: 900 }
  Doorkeeper::AccessGrant.create!(**fields, redirect_uri: callback, code_challenge_method: "S256",
    code_challenge: Doorkeeper::AccessGrant.generate_code_challenge(SecureRandom.urlsafe_base64(36)))
  McpToken.attach!(member, Doorkeeper::AccessToken.create!(**fields))
end

native = Doorkeeper::AccessToken.sole
grant = Doorkeeper::AccessGrant.sole
member = Membership.sole
raise unless member.role == "editor" && native.application == grant.application && member.user_id == User.sole.id
raise unless McpToken.count == 2 && McpToken.where(oauth_access_token: native).one? && McpToken.where(oauth_access_token: nil).one?
changed = %w[upgrade restart].include?(phase)
[ native, grant, *McpToken.all ].each do |item|
  raise unless item.membership_id == member.id && item.workspace_id == member.workspace_id
  %w[broadcast_submission broadcast_scheduling].each do |column|
    raise unless item.has_attribute?(column) == changed
    raise unless !changed || item[column] == false
  end
end
if changed
  raise if McpToken.all.any? { |token| token.broadcast_allowed?(:submit) || token.broadcast_allowed?(:schedule) }
end

# After capture the synthetic operator revokes both grants and signs out.
# The older fallback still requires that explicit reconciliation before use.
unless %w[restart reconciled].include?(phase)
  raise unless McpToken.active.count == 2 && native.accessible? && grant.accessible? && Session.sole.user == member.user
  raise unless McpToken.active.all? { |token| token.read_allowed? && token.write_allowed? }
  unless phase == "seed"
    McpToken.all.each(&:revoke!)
    grant.revoke
    Session.sole.destroy!
  end
end
unless phase == "seed"
  raise unless McpToken.active.none? && McpToken.where(revoked_at: nil).none? && Session.none? &&
    native.reload.revoked? && grant.reload.revoked?
end
raise unless Broadcast.none? && Delivery.none? && SolidQueue::Job.none?
raise unless packaged || WebMock::RequestRegistry.instance.requested_signatures.hash.empty?
if packaged && %w[seed upgrade fallback].include?(phase)
  %w[primary queue cache cable].each do |role|
    file = "production_#{role}.sqlite3"
    SQLite3::Database.open(File.join(store, file)) do |db|
      db.execute("VACUUM INTO ?", [ File.join(__dir__, "capture", file) ])
    end
  end
end
puts "PASS #{phase}"
