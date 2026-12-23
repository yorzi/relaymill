# frozen_string_literal: true

require "socket"
require "securerandom"

# Only for a fresh production image started by PackagedUpgrade.isolated.
# Keep all sessions, complete pages and generated credentials inside it.
class BroadcastReference
  ROOT = "/tmp/broadcast-reference"
  TITLES = {
    "submit" => { "en" => "IDs for MCP review submission", "zh-CN" => "MCP 提审所需编号" },
    "schedule" => { "en" => "IDs for MCP scheduling", "zh-CN" => "MCP 排期所需编号" }
  }.freeze

  def run
    check_environment
    stage("boot")
    require File.expand_path("config/environment")
    require "action_dispatch/testing/integration"
    require "nokogiri"
    Rails.logger.level = Logger::UNKNOWN
    stage("stores")
    check_stores
    @pages = { "en" => {}, "zh-CN" => {} }
    @assets = {}
    @paths = Rails.application.routes.url_helpers
    stage("setup")
    InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "owner@example.test",
      password: SecureRandom.hex(24), workspace_name: "Setup")
    @workspace = Workspace.create!(name: "Gallery")
    author, writer = sign_in("author", role: "editor")
    reviewer, reader = sign_in("reviewer", role: "viewer", approver: true)
    scheduler, planner = sign_in("scheduler", role: "editor")
    seed_draft(author.user)
    draft_path = @paths.workspace_broadcast_path(@workspace, @draft)

    stage("submission")
    hidden(writer, draft_path)
    # Discard both raw values. Only the local records are needed for the UI.
    McpToken.issue!(author, writable: true, broadcast_submission: true)
    McpToken.issue!(scheduler, writable: true, broadcast_scheduling: true)
    hidden(planner, draft_path)
    visible(author, writer, draft_path, "submit")
    raise unless BroadcastApproval.none?

    stage("pending")
    # Deliberately use the regular web forms, never an assistant or a worker.
    post_form(writer, @paths.workspace_broadcast_approvals_path(@workspace, @draft))
    @approval = @draft.broadcast_approvals.sole
    raise unless @approval.status == "pending" && @approval.submitted_by == author.user && !@approval.decided_at
    raise unless [ @workspace.id, @draft.id, @approval.id ].uniq.size == 3
    approval_path = @paths.workspace_broadcast_approval_path(@workspace, @draft, @approval)
    hidden(writer, draft_path)
    hidden(planner, approval_path)
    hidden(reader, approval_path)

    stage("decision")
    post_form(reader, @paths.approve_workspace_broadcast_approval_path(@workspace, @draft, @approval))
    raise unless @approval.reload.status == "approved" && @approval.decided_at &&
      @approval.decided_by == reviewer.user && @approval.submitted_by_id != @approval.decided_by_id
    hidden(reader, approval_path)
    hidden(writer, approval_path)
    hidden(writer, draft_path)

    stage("scheduling")
    visible(scheduler, planner, approval_path, "schedule")
    stage("revocation")
    McpToken.active.find_sole_by(membership: scheduler).revoke!
    hidden(planner, approval_path)
    raise unless McpToken.active.sole.membership == author
    McpToken.active.sole.revoke!
    raise unless McpToken.active.none? && McpToken.where.not(revoked_at: nil).count == 2

    stage("final")
    raise unless BroadcastApproval.sole == @approval && @approval.reload.status == "approved" &&
      @approval.schedule_state.nil? && @approval.scheduled_by_id.nil?
    [ writer, reader, planner ].each do |client|
      client.delete "/session", params: { authenticity_token: csrf(client) }
      raise unless client.response.redirect?
    end
    raise unless Session.none?
    check_idle
    raise unless @pages.values.all? { |pair| pair.keys == %w[submit schedule] } && @assets.size == 2
    File.write("#{ROOT}/examples.json", JSON.generate(pages: @pages, assets: @assets), mode: "wx")
    puts "PASS bilingual submission and scheduling IDs, separate reviewer, revoked access, no schedule or delivery"
  end

  private
    def check_environment
      raise unless ARGV.empty? && Dir.pwd == "/rails" && __dir__ == ROOT && RUBY_VERSION == "4.0.10" &&
        Process.uid == 1000 && Process.gid == 1000 && ENV["RAILS_ENV"] == "production"
      raise unless ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && ENV["RELAYMILL_STORAGE_DIR"] == "#{ROOT}/stores" &&
        ENV["RELAYMILL_KEY_FILE"] == "#{ROOT}/instance.keys"
      raise if ENV.keys.any? { |key| key.end_with?("DATABASE_URL") }
      raise unless (ENV.keys.grep(/\ARELAYMILL_/) - %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_STORAGE_DIR RELAYMILL_KEY_FILE]).empty?
      addresses = Socket.ip_address_list
      raise unless addresses.any? && addresses.all? { |ip| ip.ipv4_loopback? || ip.ipv6_loopback? }

      mounts = File.readlines("/proc/self/mountinfo").map(&:split)
      raise unless mounts.any? { |row| row[4] == "/" && row[5].split(",").include?("ro") }
      raise unless mounts.any? { |row| row[4] == "/tmp" && row[row.index("-") + 1] == "tmpfs" }
      [ ROOT, "#{ROOT}/stores", "#{ROOT}/instance.keys" ].each do |path|
        stat = File.stat(path)
        raise unless File.realpath(path) == path && stat.owned? && stat.dev == File.stat("/tmp").dev && (stat.mode & 0o077).zero?
      end
      raise if File.exist?("#{ROOT}/stage") || File.symlink?("#{ROOT}/stage")
    end

    def stage(name)
      File.write("#{ROOT}/stage", name)
    end

    def check_stores
      raise unless Rails.env.production? && Rails.application.config.x.ses_marketing.empty? && Rails.application.config.x.smtp_channels.empty?
      %w[primary queue cache cable].each do |role|
        db = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: role)
        raise unless db.adapter == "sqlite3" && File.realpath(db.database) == "#{ROOT}/stores/production_#{role}.sqlite3" &&
          File.stat(db.database).dev == File.stat(ROOT).dev
      end
      raise if ActiveRecord::Base.connection_pool.migration_context.needs_migration?
      raise unless [ User, Workspace, InstanceBootstrap, Session, McpToken, Broadcast, BroadcastApproval ].all?(&:none?)
      check_idle
    end

    def check_idle
      raise unless Broadcasts.dispatch_paused? && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && !ENV.key?("RELAYMILL_MCP_ORIGIN")
      raise unless [ Doorkeeper::Application, Doorkeeper::AccessGrant, Doorkeeper::AccessToken,
        SolidQueue::Job, Delivery, DeliveryAttempt, DeliveryReceipt ].all?(&:none?)
    end

    def csrf(client)
      Nokogiri::HTML5(client.response.body).css("meta[name='csrf-token']").sole["content"]
    end

    def sign_in(name, role:, approver: false)
      password = SecureRandom.hex(24)
      user = User.create!(email_address: "#{name}@example.test", password:)
      member = @workspace.memberships.create!(user:, role:, approver:)
      client = ActionDispatch::Integration::Session.new(Rails.application)
      client.host! "localhost"
      client.https!
      client.get "/session/new"
      client.post "/session", params: { email_address: user.email_address, password:, authenticity_token: csrf(client) }
      raise unless client.response.redirect? && user.sessions.one?
      [ member, client ]
    end

    def seed_draft(user)
      sender = @workspace.configure_ses!(region: "eu-west-1", from_address: "studio@example.test",
        access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
      @draft = @workspace.broadcasts.create!(id: 23, name: "Winter", topic: "notes", channel_type: "email",
        subject: "Studio", body_markdown: "Synthetic copy", scheduled_at: 1.hour.from_now, channel_account: sender)
      identity = @workspace.contacts.create!(email: "subscriber@example.test").channel_identities.sole
      identity.update!(subscribed: true)
      identity.marketing_permissions.create!(recorded_by: user, granted_at: 1.day.ago,
        address_version: identity.address_version, topic: "notes", source: "Synthetic signup")
      @draft.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id)
    end

    def post_form(client, path)
      raise unless Nokogiri::HTML5(client.response.body).css("form[action='#{path}'][method=post]").one?
      client.post path, params: { authenticity_token: csrf(client) }
      raise unless client.response.status == 303
    end

    def read(client, path)
      client.get path
      raise unless client.response.status == 200 && client.response.headers["Cache-Control"].split(",").map(&:strip).include?("no-store")
      Nokogiri::HTML5(client.response.body)
    end

    def hidden(client, path)
      raise if read(client, path).at_css("#mcp-broadcast-reference")
    end

    # Export an allowlist of UI elements, never the session, form, draft or
    # contact. Each text node is a checked translation or the exact ID JSON.
    def example(page, panel, operation, locale)
      script = page.css("script").sole["src"]
      style = page.css('link[rel="stylesheet"]').sole["href"]
      raise unless script.match?(%r{\A/vite/assets/application-[\w-]+\.js\z}) &&
        style.match?(%r{\A/assets/tailwind-[\w-]+\.css\z})
      [ script, style ].each do |path|
        @assets[path] ||= Rails.public_path.join(path.delete_prefix("/")).read
      end

      check_text = ->(node, key) { raise unless node.text == I18n.t!("mcp_access.reference.#{key}", locale:) }
      _, help, confirmation = panel.css("p")
      check_text.call(help, "#{operation}_help")
      check_text.call(confirmation, "confirm")
      nodes = [ panel ]
      if operation == "submit"
        editor = panel.parent
        raise unless editor["data-controller"] == "broadcast-reference" &&
          editor["data-action"] == "input->broadcast-reference#edit change->broadcast-reference#edit"
        notice = editor.css("#mcp-save-first").sole
        check_text.call(notice, "unsaved")
        nodes << notice
      end
      nodes.each do |node|
        node.traverse do |element|
          next if element.text?
          raise unless %w[details summary code p].include?(element.name)
          raise unless (element.keys - %w[id class dir data-operation data-broadcast-reference-target data-require-confirmation role hidden]).empty?
        end
      end
      content = panel.to_html
      if operation == "submit"
        # Use a blank field in place of the saved subject and all form data.
        content = %(<section data-controller="#{editor["data-controller"]}" data-action="#{editor["data-action"]}">) +
          %(<input id="broadcast_subject">#{content}#{notice.to_html}</section>)
      end
      style_class = operation == "submit" ? "contact-detail" : "contact-detail approval-review"
      @pages.fetch(locale)[operation] = <<~HTML
        <!doctype html><html lang="#{locale}"><head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <link rel="stylesheet" href="#{style}"><script type="module" src="#{script}"></script>
        </head><body><main class="#{style_class}" lang="#{locale}">#{content}</main></body></html>
      HTML
    end

    def visible(member, client, path, operation)
      ids = { workspace_id: @workspace.id, broadcast_id: @draft.id }
      ids[:approval_id] = @approval.id if operation == "schedule"
      TITLES.fetch(operation).each do |locale, title|
        member.user.update!(locale:)
        page = read(client, path)
        raise unless page.at_css("html")["lang"] == locale && page.at_css("meta[name='turbo-cache-control'][content='no-cache']")
        panel = page.css("#mcp-broadcast-reference").sole
        raise unless panel.name == "details" && !panel.key?("open") && panel["data-operation"] == operation &&
          panel.css("summary").sole.text.strip == title && panel.css("code[dir=ltr]").sole.text.strip == ids.to_json
        raise unless panel.css("p[data-require-confirmation]").one? && panel.css("form, button, input, a").empty?
        raise if panel.text.match?(/@example|Studio|Synthetic copy|confirm_all_contacts|review_digest|rm_|[a-f0-9]{64}/)
        raise unless panel.text.include?("schedule_broadcast") == (operation == "schedule")
        %w[preview_broadcast_approval request_broadcast_approval].each do |tool|
          raise unless panel.text.include?(tool) == (operation == "submit")
        end
        example(page, panel, operation, locale)
      end
    end
end

begin
  BroadcastReference.new.run
rescue StandardError, ScriptError
  abort "Broadcast reference check failed"
end
