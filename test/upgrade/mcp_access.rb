# frozen_string_literal: true

# Synthetic model records only. Never open an existing installation or start a listener.
phase = ARGV.fetch(0)
mode = ARGV.fetch(1)
raise unless %w[legacy choices tool-lists memberships grant-times].include?(mode)
choices = mode != "legacy"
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
  # The standalone comparison also checks the original operator's identity.
  if mode == "grant-times" && !packaged
    InstanceBootstrap.create!(id: 1, operator: user, expires_at: Time.current)
  end
  user.sessions.create!
  # Never retain raw credentials. Where available, use separate personal
  # submission and native scheduling permissions in each workspace.
  personal_options = choices ? { broadcast_submission: true } : {}
  native_options = choices ? { broadcast_scheduling: true } : {}
  client = Doorkeeper::Application.create!(issuer: issuer, confidential: false, name: "Rehearsal",
    redirect_uri: callback, scopes: "mcp:read mcp:write")
  names = [ "Access review" ]
  names << "Team" if mode == "memberships"
  names.each do |name|
    member = Workspace.create!(name: name).memberships.create!(user: user, role: "editor")
    McpToken.issue!(member, writable: true, **personal_options)
    fields = { application_id: client.id, resource_owner_id: user.id, workspace_id: member.workspace_id,
      membership_id: member.id, scopes: client.scopes.to_s, resource: "#{issuer}/mcp", expires_in: 900 }
    Doorkeeper::AccessGrant.create!(**fields, **native_options, redirect_uri: callback, code_challenge_method: "S256",
      code_challenge: Doorkeeper::AccessGrant.generate_code_challenge(SecureRandom.urlsafe_base64(36)))
    # Separate issuance from linking so the newer page cannot accidentally
    # report the local association time as the OAuth issue time.
    issued = mode == "grant-times" ? { created_at: 1.minute.ago } : {}
    McpToken.attach!(member, Doorkeeper::AccessToken.create!(**fields, **native_options, **issued))
  end
end

if mode == "memberships"
  require_relative "mcp_memberships"
  McpMemberships.verify!(phase)
else
  native = Doorkeeper::AccessToken.sole
  grant = Doorkeeper::AccessGrant.sole
  member = Membership.sole
  raise unless member.role == "editor" && native.application == grant.application && member.user_id == User.sole.id
  personal = McpToken.where(oauth_access_token: nil).sole
  linked = McpToken.where(oauth_access_token: native).sole
  raise unless McpToken.count == 2
  has_columns = choices || %w[upgrade restart].include?(phase)
  [ native, grant, personal, linked ].each do |item|
    raise unless item.membership_id == member.id && item.workspace_id == member.workspace_id
    columns = %w[broadcast_submission broadcast_scheduling]
    raise unless columns.all? { |column| item.has_attribute?(column) == has_columns }
    next unless has_columns

    expected = [ choices && item == personal, choices && item != personal ]
    raise unless columns.map { |column| item[column] } == expected
    if item.is_a?(McpToken) && !item.revoked_at
      raise unless [ item.broadcast_allowed?(:submit), item.broadcast_allowed?(:schedule) ] == expected
    end
  end

  # Only the tool-list rehearsal starts without a method list. The next
  # rehearsal keeps that list and adds a source and issue time on upgrade.
  if %w[tool-lists grant-times].include?(mode)
    upgraded = %w[upgrade restart].include?(phase)
    tokens = McpToken.active.order(:id).to_a
    raise unless tokens == (%w[restart reconciled].include?(phase) ? [ personal ] : [ personal, linked ])

    tokens.each do |token|
      options = token == personal ? %w[preview_broadcast_approval request_broadcast_approval] : %w[schedule_broadcast]
      %w[en zh-CN].each do |locale|
        html = I18n.with_locale(locale) do
          McpTokensController.render(partial: "mcp_tokens/details", locals: { token: token })
        end
        raise if html.include?(token.token_digest)

        page = Nokogiri::HTML5.fragment(html)
        raise unless page.css(".mcp-operations .granted").one? && page.css(".mcp-operations .not-granted").one?
        if mode == "grant-times"
          times = [ token.expires_at.utc ]
          if upgraded
            origin = page.css(".mcp-origin").sole
            issued = token == personal ? personal.created_at.utc : native.created_at.utc
            times.unshift(issued)
            raise unless origin.css("time").sole.text == issued.to_s
            if token == personal
              raise unless origin.css("bdi").empty? && origin.text.include?(locale == "en" ? "Personal token" : "个人令牌")
            else
              raise unless origin.css("bdi").sole.text == "Rehearsal" && issued < linked.created_at
            end
          else
            raise unless page.css(".mcp-origin").empty?
          end
          raise unless page.css("time").map { |node| node["datetime"] } == times.map(&:iso8601)
        end
        if upgraded || mode == "grant-times"
          names = %w[workspace_summary suggest_email_draft] + options
          raise unless page.css(".mcp-tools dt").map(&:text).sort == names.sort
          title = locale == "en" ? "Available tools (#{names.size})" : "可调用的工具（#{names.size}）"
          raise unless page.css(".mcp-tools summary").sole.text == title
        else
          raise unless page.css(".mcp-tools").empty?
        end
      end
    end
  end

  # After capture the operator revokes the app access and code and signs out.
  # Only the legacy rehearsal also retires the personal token.
  # The older fallback still requires that explicit reconciliation before use.
  unless %w[restart reconciled].include?(phase)
    raise unless McpToken.active.count == 2 && native.accessible? && grant.accessible? && Session.sole.user == member.user
    raise unless McpToken.active.all? { |token| token.read_allowed? && token.write_allowed? }
    unless phase == "seed"
      linked.revoke!
      personal.revoke! unless choices
      grant.revoke
      Session.sole.destroy!
    end
  end
  unless phase == "seed"
    survivors = choices ? [ personal.id ] : []
    raise unless McpToken.active.ids == survivors && McpToken.where(revoked_at: nil).ids == survivors
    raise unless Session.none? && native.reload.revoked? && grant.reload.revoked?
    if choices
      retained = McpToken.active.sole
      raise unless retained.read_allowed? && retained.write_allowed? &&
        retained.broadcast_allowed?(:submit) && !retained.broadcast_allowed?(:schedule)
    end
  end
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
