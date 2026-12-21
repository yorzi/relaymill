# frozen_string_literal: true

require "action_dispatch/testing/integration"
require "nokogiri"

# The caller checks the isolated storage and key paths before boot.
# Only stripped pages and public assets may leave this process.
module ConsentCheck
  module_function

  def run(phase)
    raise unless %w[pages verify].include?(phase) && Rails.env.production? &&
      ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && ENV["RELAYMILL_MCP_ORIGIN"] == "https://localhost"
    raise unless Broadcasts.dispatch_paused? && User.none? && Workspace.none?
    password = SecureRandom.hex(24)
    InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "operator@example.test",
      password: SecureRandom.hex(24), workspace_name: "Studio")
    user = User.create!(email_address: "member@example.test", password:)
    # Distinct membership and workspace IDs make a binding mix-up observable.
    first = Workspace.sole.memberships.create!(user:, role: "editor")
    second = Workspace.create!(name: "Gallery").memberships.create!(user:, role: "editor")
    raise if [ first, second ].any? { |member| member.workspace_id == member.id }

    choices = JSON.parse(File.read(File.join(__dir__, "choices.json"))) if phase == "verify"
    pages = {}
    assets = {}
    %w[en zh-CN].each do |locale|
      stage("login")
      user.update!(locale:)
      browser = ActionDispatch::Integration::Session.new(Rails.application)
      browser.host! "localhost"
      browser.https!
      browser.get "/session/new"
      csrf = Nokogiri::HTML5(browser.response.body).at_css("meta[name='csrf-token']")["content"]
      browser.post "/session", params: { email_address: user.email_address, password:, authenticity_token: csrf }
      raise unless browser.response.redirect?

      stage("register")
      redirect_uri = "http://127.0.0.1:43210/return"
      scope = "mcp:read mcp:write"
      browser.post "/oauth/register", as: :json, params: { client_name: "Studio", scope:, redirect_uris: [ redirect_uri ] }
      raise unless browser.response.status == 201
      client_id = JSON.parse(browser.response.body).fetch("client_id")

      stage("authorize")
      verifier = SecureRandom.urlsafe_base64(36)
      state = SecureRandom.urlsafe_base64
      resource = "https://localhost/mcp"
      browser.get "/oauth/authorize", params: { client_id:, redirect_uri:, scope:, state:, resource:, response_type: "code",
        code_challenge_method: "S256", code_challenge: Doorkeeper::AccessGrant.generate_code_challenge(verifier) }
      raise unless browser.response.status == 200 && browser.response.headers["Cache-Control"].split(",").map(&:strip).include?("no-store")
      page = Nokogiri::HTML5(browser.response.body)
      raise unless page.at_css("html")["lang"] == locale &&
        page.css("select[name=membership_id] option").map { |option| option["value"] } == [ "", first.id.to_s, second.id.to_s ]
      if phase == "pages"
        stage("assets")
        pages[locale] = export_page(page, assets)
        next
      end

      stage("decision")
      scheduling = locale == "en"
      member, other = scheduling ? [ first, second ] : [ second, first ]
      option = scheduling ? "broadcast_scheduling" : "broadcast_submission"
      selection = choices.fetch(locale)
      raise unless selection == { "decision" => "allow", "membership_id" => member.id.to_s, option => "1" }
      browser.post "/oauth/authorize", params: selection.merge(
        "authenticity_token" => page.at_css('meta[name="csrf-token"]')["content"],
        "consent_id" => page.at_css("input[name=consent_id]")["value"])
      raise unless browser.response.status == 303
      callback = URI.parse(browser.response.headers.fetch("Location"))
      raise unless callback.origin + callback.path == redirect_uri
      result = URI.decode_www_form(callback.query).to_h
      raise unless result.values_at("state", "iss") == [ state, "https://localhost" ]
      stage("exchange")
      reply = token_request("token", client_id:, redirect_uri:, resource:, code: result.fetch("code"),
        grant_type: "authorization_code", code_verifier: verifier)
      token = reply.fetch("access_token")
      stage("tools")
      check_grant(token, member, other, scheduling)
      stage("revoke")
      token_request("revoke", client_id:, token:)
      raise unless McpToken.active.none? && McpToken.authenticate_oauth(token).nil?
    end
    stage("final")
    count = phase == "pages" ? 0 : 2
    raise unless Doorkeeper::Application.count == 2 && Doorkeeper::AccessGrant.count == count &&
      Doorkeeper::AccessToken.count == count && McpToken.count == count && McpToken.active.none? &&
      Broadcast.none? && BroadcastApproval.none? && DraftProposal.none? && Delivery.none? && SolidQueue::Job.none?
    JSON.generate(pages:, assets:) if phase == "pages"
  end

  def stage(name)
    File.write(File.join(__dir__, "stage"), name)
  end

  def export_page(page, assets)
    # No cookies, CSRF fields, callback details or one-time values cross boots.
    page.css("meta[name^=csrf-], input[type=hidden], main code").remove
    script = page.css("script").sole["src"]
    style = page.css('link[rel="stylesheet"]').sole["href"]
    raise unless script.match?(%r{\A/vite/assets/application-[\w-]+\.js\z}) &&
      style.match?(%r{\A/assets/tailwind-[\w-]+\.css\z})

    [ script, style ].each do |path|
      assets[path] ||= Rails.public_path.join(path.delete_prefix("/")).read
    end
    page.to_html
  end

  def token_request(action, params)
    reply = Rack::MockRequest.new(Rails.application).post("https://localhost/oauth/#{action}",
      "HTTP_HOST" => "localhost", "CONTENT_TYPE" => "application/x-www-form-urlencoded",
      "REMOTE_ADDR" => "192.0.2.1", input: URI.encode_www_form(params))
    raise unless reply.status == 200 && reply["cache-control"] == "no-store"
    JSON.parse(reply.body)
  end

  def rpc(token, method, params = {})
    reply = Rack::MockRequest.new(Rails.application).post("https://localhost/mcp",
      "HTTP_HOST" => "localhost", "HTTP_AUTHORIZATION" => "Bearer #{token}", "REMOTE_ADDR" => "192.0.2.1",
      "HTTP_ACCEPT" => "application/json, text/event-stream", "CONTENT_TYPE" => "application/json",
      "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25", input: JSON.generate(jsonrpc: "2.0", method:, id: 1, params:))
    raise unless reply.status == 200
    JSON.parse(reply.body).fetch("result")
  end

  def check_grant(token, member, other, scheduling)
    access = McpToken.active.sole
    raise unless access.membership == member && access.workspace == member.workspace && access.user == member.user &&
      access.broadcast_allowed?(:schedule) == scheduling && access.broadcast_allowed?(:submit) != scheduling

    extra = scheduling ? %w[schedule_broadcast] : %w[preview_broadcast_approval request_broadcast_approval]
    methods = rpc(token, "tools/list").fetch("tools").pluck("name")
    raise unless methods.sort == (%w[workspace_summary suggest_email_draft] + extra).sort
    summary = lambda do |workspace|
      rpc(token, "tools/call", name: "workspace_summary", arguments: { workspace_id: workspace.id })
    end
    result = summary.call(member.workspace)
    raise if result["isError"] || JSON.parse(result.fetch("content").first.fetch("text")).fetch("broadcasts") != 0
    raise unless summary.call(other.workspace)["isError"]
  end
end
