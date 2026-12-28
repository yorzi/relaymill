# frozen_string_literal: true

require "base64"
require "digest"
require "json"
require "openssl"
require "securerandom"
require "socket"
require "timeout"
require_relative "packaged"
require_relative "../support/mcp_local_client"

# One temporary production host behind the kit's own loopback HTTPS proxy.
# Both images must already be verified. No existing preview or service volume
# is mounted. Only the socket is shared. The application has no network.
class PackagedMcp
  ROOT = "/data/caddy/pki/authorities/local/root.crt"
  CONFIG = File.expand_path("../../deploy/local/Caddyfile", __dir__)
  EMAIL = "studio@example.test"
  BOOT = <<~'SH'
    umask 077
    root=/tmp/consent
    mkdir -p "$root/stores"
    head -c "$1" | tar -xf - -C "$root"
    export HOME=/tmp RELAYMILL_KEY_FILE=/run/secrets/instance_keys RELAYMILL_STORAGE_DIR="$root/stores"
    mv "$root/instance.keys" "$RELAYMILL_KEY_FILE"
    bin/rails db:prepare </dev/null >/dev/null 2>&1 || exit 11
    exec bundle exec ruby "$root/mcp_server.rb" 3>&1 >/dev/null 2>&1
  SH

  def initialize(web, proxy)
    @platform = PackagedUpgrade.platform(web)
    raise "Check kit images" unless proxy != web && PackagedUpgrade.platform(proxy) == @platform
    @web, @proxy = web, proxy
  end

  def run(operation: :submit, node_operation: nil)
    @revisit = operation == :team_revisit
    operation = :team if @revisit
    @reconnect = operation == :reconnect
    operation = :submit if @reconnect
    raise ArgumentError, "Choose a supported rehearsal" unless %i[submit schedule team].include?(operation)
    choices = operation == :team ? %i[submit schedule] : [ operation ]
    unless node_operation.nil? || choices.include?(node_operation)
      raise ArgumentError, "Choose one client for the matching grant"
    end
    @node_operation = node_operation

    @operation = operation
    @stage = "setup"
    @volume = docker("volume", "create", "--driver", "local", "--opt", "type=tmpfs",
      "--opt", "device=tmpfs", "--opt", "o=mode=1777")
    raise unless id?(@volume)

    begin
      # An internal-only bridge can suppress even explicit host mappings.
      # Only the proxy joins this bridge. The host runs with --network none.
      @network = docker("network", "create", "--opt", "com.docker.network.bridge.enable_ip_masquerade=false",
        "--opt", "com.docker.network.bridge.host_binding_ipv4=127.0.0.1", "mcp-test-#{SecureRandom.hex(10)}")
      raise unless id?(@network)
      @stage = "proxy"
      start_proxy
      @stage = "application"
      start_app
      @stage = "TLS"
      verify_tls
      @stage = "SDK"
      @operation == :team ? run_team : run_client
      @stage = "revocation"
      @commands.puts "finish"
      raise unless receive(@events) == "ok" && @application.join(30)&.value&.success?
    rescue StandardError
      abort "Packaged MCP stopped during #{@stage}"
    ensure
      cleanup
    end
    puts "PASS #{@platform} packaged discovery, registration, Chromium consent and direct SDK callback over loopback"
    puts "PASS Node SDK #{@node_operation} grant through the packaged HTTPS proxy" if @node_operation
    puts "PASS declined scheduling, reconnected explicitly, one registration, one exchange for submission only" if @reconnect
    if @operation == :team
      puts "PASS two separate SDK grants, keyboard approval and one saved schedule, overdue control held"
      puts "PASS scheduler revoked access before the reviewer withdrew approval, original UTC time preserved"
      puts "PASS scheduler reloaded saved schedules and revisited the withdrawn request without changes" if @revisit
      puts "PASS dispatch paused, no jobs, attempts or deliveries"
      return
    end
    choice = @operation == :schedule ? "scheduling" : "submission"
    puts "PASS #{choice} only in Gallery, one suggestion, live role changes and revocation with a separate personal grant"
    puts "PASS dispatch paused, no approvals, jobs, attempts or deliveries"
  end

  private
    def id?(value)
      value&.match?(/\A[a-f0-9]{64}\z/)
    end

    def docker(*arguments)
      output, _, status = Open3.capture3("docker", *arguments)
      raise "Local Docker operation failed" unless status.success?
      output.strip
    end

    def create(image, flags, *command)
      id = docker("create", "--platform", @platform, "--pull", "never", "--log-driver", "none",
        "--user", "1000:1000", "--security-opt", "no-new-privileges", "--cap-drop", "ALL",
        "--read-only", "--tmpfs", "/tmp:mode=1777", "--entrypoint", "/bin/sh",
        *flags, image, "-ec", *command)
      raise unless id?(id)
      id
    end

    def socket_volume
      "type=volume,source=#{@volume},target=/run/relaymill,volume-nocopy"
    end

    def start_proxy
      config = File.binread(CONFIG)
      raise unless Digest::SHA256.hexdigest(config) == "f3eaa2eb5e094e172e7f1685dfad5363c7743a948d56443beef15be244b5369b"
      @gateway = create(@proxy, [
        "--network", @network, "--publish", "127.0.0.1::8443", "--mount", "#{socket_volume},readonly",
        "--tmpfs", "/data:mode=0700,uid=1000,gid=1000", "--tmpfs", "/config:mode=0700,uid=1000,gid=1000"
      ], 'printf "%s" "$1" >/tmp/Caddyfile; exec caddy run --config /tmp/Caddyfile --adapter caddyfile', "proxy", config)
      docker("start", @gateway)
      binding = docker("port", @gateway)
      match = /\A8443\/tcp -> 127\.0\.0\.1:(\d+)\z/.match(binding)
      raise unless match && (@port = Integer(match[1])).between?(1024, 65_535)
      @origin = "https://localhost:#{@port}"
    end

    def boot_files
      files = {
        "mcp_server.rb" => File.binread(File.join(__dir__, "mcp_server.rb")),
        "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
      }
      files["mcp_team_server.rb"] = File.binread(File.join(__dir__, "mcp_team_server.rb")) if @operation == :team
      files
    end

    def start_app
      payload = PackagedUpgrade.pack_files(boot_files)
      @host = create(@web, [
        "--network", "none", "-i", "--mount", socket_volume,
        "--tmpfs", "/run/secrets:mode=0700,uid=1000,gid=1000",
        "--tmpfs", "/rails/tmp:mode=1777", "--tmpfs", "/rails/log:mode=1777",
        "-e", "RELAYMILL_PAUSE_DISPATCH=1", "-e", "RELAYMILL_MCP_ORIGIN=#{@origin}"
      ], self.class::BOOT, "host", payload.bytesize.to_s)
      @commands, @events, @application = Open3.popen2("docker", "start", "-ai", @host, err: File::NULL)
      @commands.binmode
      @commands.write(payload)
      if @operation == :team
        @logins = %w[author scheduler reviewer].map { |name| [ "#{name}@example.test", SecureRandom.hex(24) ] }
        @password = @logins.map(&:last)
      else
        @password = SecureRandom.hex(24)
      end
      @commands.puts JSON.generate([ EMAIL, @password, @reconnect ? :reconnect : @operation, @node_operation ])
      @members = JSON.parse(receive(@events, seconds: 180))
      raise unless @members.is_a?(Array) && @members.uniq.size == 2 && @members.size == 2 &&
        @members.all? { |id| id.is_a?(Integer) && id.positive? }
    end

    # Verify the hostname with this proxy's CA before giving the browser its
    # temporary TLS public key. Do not change the system trust store.
    def verify_tls
      Timeout.timeout(20) do
        loop do
          break if trust_proxy

          sleep 0.2
        end
      end
    end

    def trust_proxy
      @ca, _, status = Open3.capture3("docker", "exec", @gateway, "cat", ROOT)
      return false unless status.success?

      store = OpenSSL::X509::Store.new
      store.add_cert(OpenSSL::X509::Certificate.new(@ca))
      context = OpenSSL::SSL::SSLContext.new
      context.set_params(cert_store: store, verify_mode: OpenSSL::SSL::VERIFY_PEER, verify_hostname: true)
      TCPSocket.open("127.0.0.1", @port) do |tcp|
        socket = OpenSSL::SSL::SSLSocket.new(tcp, context)
        socket.hostname = "localhost"
        socket.connect
        socket.post_connection_check("localhost")
        @pin = Base64.strict_encode64(Digest::SHA256.digest(socket.peer_cert.public_key.public_to_der))
        socket.close
      end
      true
    rescue Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError
      false
    end

    def receive(pipe, seconds: 45)
      line = Timeout.timeout(seconds) { pipe.gets(16_384) }
      raise unless line&.end_with?("\n")
      if pipe == @events && (match = /\Afailed ([a-z-]+)\n\z/.match(line))
        phases = %w[start fixture listener consent viewer editor exchange revocation
          team-preview team-submission team-pending team-approved team-review team-scheduled team-revoked team-finish team-revisit]
        raise unless phases.include?(match[1])
        @stage = "server #{match[1]}"
        raise
      end
      line.chomp
    end

    # Each process receives only its own grant. In the team check, the
    # other operation stays with Python and approval stays in the browser.
    def with_grant(operation, login)
      @stage = "#{operation} consent"
      sdk = @node_operation == operation ? :node : :python
      team = @operation == :team
      mode = team && sdk == :python ? "team_#{operation}" : operation
      mode = :reconnect if @reconnect
      choice = sdk == :node ? "node_#{operation}" : operation
      McpLocalClient.with_sdk(@origin, nil, *@members, ca: @ca, sdk:, operation: mode) do |client, url|
        if @reconnect
          @stage = "decline scheduling"
          refusal = sdk == :node ? :node_deny_schedule : :deny_schedule
          McpLocalClient.browser!(@origin, @members.first, *login, url:, pin: @pin, operation: refusal)
          url = McpLocalClient.reconnect!(client, url) { checkpoint("denied") }
          @stage = "reconnect for submission"
        end
        McpLocalClient.browser!(@origin, @members.first, *login, url:, pin: @pin, operation: choice)
        client.puts(team ? "broadcast" : "suggest") if sdk == :node
        yield client, choice
      end
    end

    def team_browser(action, target, *logins)
      @stage = "keyboard #{action}"
      input = JSON.generate([ @origin, target.merge(action:, pin: @pin), *logins ])
      settings = ENV.to_h.slice("PATH", "HOME", "TMPDIR", "PLAYWRIGHT_BROWSERS_PATH")
      output, _, status = Open3.capture3(settings, "node", File.expand_path("../support/mcp_team.mjs", __dir__),
        stdin_data: input, unsetenv_others: true)
      raise unless status.success? && output == "ok\n"
    end

    def checkpoint(command, expected = command)
      @commands.puts command
      raise unless receive(@events) == expected
    end

    def run_team
      author, scheduler, reviewer = @logins
      draft = JSON.parse(receive(@events))
      raise unless draft.fetch("workspace_id") == @members.first && draft.fetch("segmented") == false
      approval = nil
      with_grant(:submit, author) do |client|
        @stage = "submission preview"
        client.puts JSON.generate(draft)
        raise unless receive(client) == "preview"
        checkpoint("preview")
        @stage = "confirmed submission"
        client.puts "confirm"
        approval = Integer(receive(client), 10)
        raise unless approval.positive?
        checkpoint("submitted #{approval}", "submitted")
      end
      with_grant(:schedule, scheduler) do |client|
        @stage = "pending approval"
        client.puts JSON.generate(draft.merge("approval_id" => approval))
        raise unless receive(client) == "pending"
        checkpoint("pending")
        team_browser("approve", { approval: }, author, reviewer)
        @stage = "overdue control"
        @commands.puts "approved"
        client.puts receive(@events)
        raise unless receive(client) == "review"
        checkpoint("review")
        @stage = "confirmed schedule"
        client.puts "confirm"
      end
      @commands.puts "scheduled"
      target = JSON.parse(receive(@events))
      raise unless target.fetch("approval") == approval
      team_browser("revoke", @revisit ? target.merge(reload: true) : target, scheduler)
      checkpoint("revoked")
      target = target.except("grant")
      team_browser("withdraw", target, reviewer)
      if @revisit
        checkpoint("withdrawn")
        team_browser("revisit", target, scheduler)
      end
    end

    def run_client
      with_grant(@operation, [ EMAIL, @password ]) do |client, choice|
        @stage = "exchange"
        raise unless receive(client) == "ready"

        %w[viewer editor].each do |role|
          @stage = role
          @commands.puts role
          raise unless receive(@events) == role
          client.puts role
          raise unless receive(client) == role
          McpLocalClient.browser!(@origin, @members.first, EMAIL, @password, role:, pin: @pin, operation: choice)
        end
      end
    end

    def cleanup
      @commands&.close
      @events&.close
      # Only full IDs returned by this run's creates, never names or tags.
      results = [ @host, @gateway ].compact.map do |id|
        system("docker", "container", "stop", "--time", "5", id, out: File::NULL, err: File::NULL)
        system("docker", "container", "rm", "-v", id, out: File::NULL, err: File::NULL)
      end
      results << system("docker", "volume", "rm", @volume, out: File::NULL, err: File::NULL)
      if id?(@network)
        results << system("docker", "network", "rm", @network, out: File::NULL, err: File::NULL)
      end
      abort "Check disposable MCP container cleanup" unless results.all?
    end
end

if $PROGRAM_NAME == __FILE__
  modes = {
    "--schedule" => [ :schedule, nil ], "--team" => [ :team, nil ],
    "--team-revisit" => [ :team_revisit, nil ],
    "--node-submit" => [ :submit, :submit ], "--node-schedule" => [ :schedule, :schedule ],
    "--node-author" => [ :team, :submit ], "--node-scheduler" => [ :team, :schedule ],
    "--python-reconnect" => [ :reconnect, nil ], "--node-reconnect" => [ :reconnect, :submit ]
  }
  operation, node_operation = modes.key?(ARGV.first) ? modes.fetch(ARGV.shift) : [ :submit, nil ]
  abort "Usage: ruby test/upgrade/packaged_mcp.rb [#{modes.keys.join(' | ')}] CORE_IMAGE_ID PROXY_IMAGE_ID" unless
    ARGV.size == 2 && ARGV.uniq.size == 2 && ARGV.all? { |id| id.match?(/\Asha256:[a-f0-9]{64}\z/) }
  PackagedMcp.new(*ARGV).run(operation:, node_operation:)
end
