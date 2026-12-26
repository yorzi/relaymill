# frozen_string_literal: true

# One disposable production boot. The parent keeps the browser and SDK
# outside this process. Only fixture IDs and fixed markers leave on fd 3.
STDOUT.reopen(File::NULL, "w")
STDERR.reopen(File::NULL, "w")
control = IO.for_fd(3, "w")
control.sync = true

def check_choice(record, operation)
  raise unless record.broadcast_submission? == (operation == "submit") &&
    record.broadcast_scheduling? == (operation == "schedule")
end

def check_role(member, role, operation)
  grant = McpToken.active.where(membership: member).sole
  check_choice(grant, operation)
  editor = role == "editor"
  raise unless grant.oauth_access_token_id && grant.membership.role == role && grant.read_allowed? &&
    grant.workspace_id == member.workspace_id && grant.user_id == member.user_id &&
    grant.write_allowed? == editor && grant.broadcast_allowed?(:submit) == (editor && operation == "submit") &&
    grant.broadcast_allowed?(:schedule) == (editor && operation == "schedule")
  grant
end

def check_protocol(requests, reconnect: false)
  expected = [ [ "POST", "/mcp", 401 ], [ "GET", "/.well-known/oauth-protected-resource/mcp", 200 ],
    [ "GET", "/.well-known/oauth-authorization-server", 200 ] ]
  raise unless (expected - requests).empty?
  oauth = requests.select { |_, path, _| path.start_with?("/oauth/") }
  visit = [ [ "GET", "/oauth/authorize", 302 ], [ "GET", "/oauth/authorize", 200 ], [ "POST", "/oauth/authorize", 303 ] ]
  visits = visit * (reconnect ? 2 : 1)
  raise unless oauth == [ [ "POST", "/oauth/register", 201 ], *visits, [ "POST", "/oauth/token", 200 ] ]
end

def check_client(client, origin, operation, node_operation)
  expected = operation == node_operation ? "Local Node SDK" : "Local Python SDK"
  raise unless client.issuer == origin && !client.confidential? && client.name == expected
end

def check_exchange(origin, member, grant, operation, node_operation)
  client = Doorkeeper::Application.sole
  code = Doorkeeper::AccessGrant.sole
  access = Doorkeeper::AccessToken.sole
  check_client(client, origin, operation, node_operation)
  raise unless code.revoked? && code.code_challenge_method == "S256" && code.redirect_uri == client.redirect_uri
  raise unless access.expires_in == 900 && access.accessible? && access == grant.oauth_access_token
  [ code, access ].each do |record|
    check_choice(record, operation)
    raise unless record.application_id == client.id && record.resource_owner_id == member.user_id &&
      record.membership_id == member.id && record.workspace_id == member.workspace_id &&
      record.resource == "#{origin}/mcp"
  end
  proposal = DraftProposal.sole
  raise unless proposal.membership == member && proposal.workspace_id == member.workspace_id &&
    proposal.mcp_token == grant && proposal.source == "mcp" && proposal.request_id == "winter" && !proposal.confirmed_at
end

begin
  phase = "start"
  origin = ENV.fetch("RELAYMILL_MCP_ORIGIN")
  port = origin[/\Ahttps:\/\/localhost:([1-9]\d{3,4})\z/, 1]
  raise unless ARGV.empty? && Process.uid == 1000 && Process.euid == 1000 && Dir.pwd == "/rails" &&
    __dir__ == "/tmp/consent" && ENV["RAILS_ENV"] == "production" && port && port.to_i.between?(1024, 65_535) &&
    ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && !ENV.key?("RELAYMILL_RESTORE_REVIEW")
  { "RELAYMILL_STORAGE_DIR" => "/tmp/consent/stores", "RELAYMILL_KEY_FILE" => "/run/secrets/instance_keys" }.each do |key, name|
    path = ENV.fetch(key)
    raise unless path == name && File.realpath(path) == path
  end
  raise if %w[DATABASE_URL PRIMARY_DATABASE_URL QUEUE_DATABASE_URL CACHE_DATABASE_URL CABLE_DATABASE_URL SCHEMA].any? { |key| ENV.key?(key) }
  socket = "/run/relaymill/web.sock"
  raise if File.exist?(socket) || File.symlink?(socket)

  require File.expand_path("config/application")
  Rails.application.config.logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(nil))
  require File.expand_path("config/environment")
  require "puma"
  raise unless Rails.env.production? && Broadcasts.dispatch_paused?
  raise unless [ User, Workspace, Membership, InstanceBootstrap, McpToken, Doorkeeper::Application,
    Doorkeeper::AccessGrant, Doorkeeper::AccessToken, DraftProposal, Broadcast, BroadcastApproval,
    Delivery, DeliveryAttempt, SolidQueue::Job ].all?(&:none?)

  phase = "fixture"
  raise unless STDIN.stat.pipe? || STDIN.stat.socket?
  line = STDIN.gets(256)
  raise unless line&.end_with?("\n")
  settings = JSON.parse(line)
  raise unless settings.is_a?(Array) && settings.length == 4
  email, password, operation, node_operation = settings
  reconnect = operation == "reconnect"
  operation = "submit" if reconnect
  raise unless node_operation.nil? || (%w[submit schedule].include?(node_operation) && [ "team", node_operation ].include?(operation))
  raise unless email == "studio@example.test"
  if operation == "team"
    require_relative "mcp_team_server"
    team = PackagedMcpTeam.new(password, node_operation)
  else
    raise unless password.is_a?(String) && password.match?(/\A[a-f0-9]{48}\z/) &&
      %w[submit schedule].include?(operation)
    InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "operator@example.test",
      password: SecureRandom.hex(24), workspace_name: "Studio")
    user = User.create!(email_address: email, password:)
    studio = Workspace.sole.memberships.create!(user:, role: "editor")
    gallery = Workspace.create!(name: "Gallery").memberships.create!(user:, role: "editor")
    raise if [ studio, gallery ].any? { |member| member.workspace_id == member.id }

    personal = McpToken.issue!(studio, writable: true)
    original = McpToken.active.sole
  end

  phase = "listener"
  requests = []
  server = Puma::Server.new(lambda do |env|
    raise unless env.fetch("puma.socket").getpeereid.first == Process.uid && env["HTTP_HOST"] == origin.delete_prefix("https://") &&
      env["HTTP_X_FORWARDED_PROTO"] == "https" && Rack::Request.new(env).base_url == origin
    response = Rails.application.call(env)
    requests << [ env.fetch("REQUEST_METHOD"), env.fetch("PATH_INFO"), response.first ]
    response
  end)
  begin
    listener = server.add_unix_listener(socket, 0o177, 0o600)
    raise unless File.socket?(socket) && File.stat(socket).owned? && File.stat(socket).mode & 0o777 == 0o600
    started = server.run
    control.puts JSON.generate(team ? team.members : [ gallery.workspace_id, studio.workspace_id ])

    phase = "consent"
    if team
      team.run!(control, requests) { |step| phase = step }
    else
      if reconnect
        raise unless STDIN.gets(16) == "denied\n"
        check_client(Doorkeeper::Application.sole, origin, operation, node_operation)
        raise unless Doorkeeper::AccessGrant.none? && Doorkeeper::AccessToken.none? && DraftProposal.none? &&
          McpToken.sole == original && McpToken.authenticate(personal) == original && Broadcasts.dispatch_paused?
        control.puts "denied"
      end
      raise unless STDIN.gets(16) == "viewer\n"
      grant = check_role(gallery, "editor", operation)
      %w[viewer editor].zip(%w[editor finish]).each do |role, command|
        phase = role
        gallery.update!(role:)
        raise unless check_role(gallery, role, operation) == grant
        offset = requests.length
        control.puts role
        raise unless STDIN.gets(16) == "#{command}\n"
        recent = requests.drop(offset)
        raise unless recent.count([ "POST", "/mcp", 200 ]) >= 2
        [ studio, gallery ].each do |member|
          raise unless recent.include?([ "GET", "/workspaces/#{member.workspace_id}/mcp_tokens", 200 ])
        end
      end
    end
  ensure
    server.stop(true) if started
    File.unlink(socket) if listener && File.socket?(socket)
  end

  unless team
    phase = "exchange"
    check_protocol(requests, reconnect:)
    check_exchange(origin, gallery, grant, operation, node_operation)
    phase = "revocation"
    grant.revoke!
    raise unless grant.reload.revoked_at && grant.oauth_access_token.revoked? && McpToken.count == 2 &&
      McpToken.active.sole == original && McpToken.authenticate(personal) == original && original.membership == studio
    raise unless original.reload.read_allowed? && original.write_allowed? &&
      !original.broadcast_allowed?(:submit) && !original.broadcast_allowed?(:schedule)
    raise unless Broadcasts.dispatch_paused? && Broadcast.none? && BroadcastApproval.none? &&
      Delivery.none? && DeliveryAttempt.none? && SolidQueue::Job.none?
  end
  control.puts "ok"
rescue StandardError
  control.puts "failed #{phase}"
  exit 1
end
