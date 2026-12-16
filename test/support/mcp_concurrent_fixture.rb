# frozen_string_literal: true

require "net/http"
require "base64"

# A second, SDK-independent client for the disposable host. Pair requests at
# Puma's entry point so that a serial test run cannot pass as concurrent.
class McpConcurrentFixture
  VERSION = "2025-11-25"
  BASE = %w[suggest_email_draft workspace_summary].freeze

  def initialize
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?
    @arrivals = Queue.new
    @release = Queue.new
  end

  def arrive(label)
    return unless label
    @arrivals << label
    raise unless @release.pop(timeout: 15) == label
  end

  def author_for(workspace)
    workspace.memberships.create!(user: user("author"), role: "editor")
  end

  def exercise!(origin, personal, author, scheduler, other, callback, &consent)
    @origin = URI(origin)
    raise unless @origin.scheme == "http" && @origin.host == "127.0.0.1"
    @author, @scheduler = author, scheduler
    native = authorize(callback, &consent)
    [ personal, native ].each do |key|
      result = rpc(key, "initialize", { protocolVersion: VERSION, capabilities: {}, clientInfo: { name: "Local", version: "1" } })
      raise unless result.fetch("protocolVersion") == VERSION
      rpc(key, "notifications/initialized", {})
    end

    submit, schedule = together("list", personal, native) do |key|
      rpc(key, "tools/list", {}, "list").fetch("tools").pluck("name").sort
    end
    raise unless submit == (%w[preview_broadcast_approval request_broadcast_approval] + BASE).sort
    raise unless schedule == ([ "schedule_broadcast" ] + BASE).sort

    draft = McpBroadcastFixture.draft(author)
    ids = { workspace_id: author.workspace_id, broadcast_id: draft.id }
    wrong = ids.merge(workspace_id: other.workspace_id)
    raise unless call(personal, "preview_broadcast_approval", wrong) == { "code" => "unavailable" }
    raise unless call(native, "schedule_broadcast", wrong) == { "code" => "unavailable" }
    preview = call(personal, "preview_broadcast_approval", ids)
    raise unless preview["requires_confirmation"] && preview["count"] == 1
    request = ids.merge(review_digest: preview.fetch("review_digest"), confirm_all_contacts: true)
    replies = together("submit", personal, personal) { |key| call(key, "request_broadcast_approval", request, "submit") }
    approval = draft.broadcast_approvals.sole
    raise unless replies.include?({ "approval_id" => approval.id, "state" => "pending" }) &&
      replies.include?({ "code" => "review_active" }) && approval.submitted_by == author.user

    args = ids.merge(approval_id: approval.id, confirm_all_contacts: true)
    raise unless call(native, "schedule_broadcast", args) == { "code" => "approval_required" }
    raise unless approval.reload.schedule_state.nil? && approval.status == "pending"
    @reviewer = user("reviewer")
    author.workspace.memberships.create!(user: @reviewer, role: "viewer", approver: true)
    raise unless approval.decide!(@reviewer, "approved") == :ok
    # Count committed transitions, not the two successful responses.
    transitions = Queue.new
    BroadcastApproval.after_update_commit do
      transitions << id if saved_change_to_schedule_state?(from: nil, to: "scheduled")
    end
    results = together("schedule", native, native) { |key| call(key, "schedule_broadcast", args, "schedule") }
    raise unless transitions.size == 1 && transitions.pop == approval.id
    raise unless results == [ { "approval_id" => approval.id, "state" => "scheduled" } ] * 2
  end

  def verify!
    raise unless McpToken.active.order(:id).pluck(:membership_id, :broadcast_submission, :broadcast_scheduling) ==
      [ [ @author.id, true, false ], [ @scheduler.id, false, true ] ]
    approval = BroadcastApproval.sole
    raise unless approval.submitted_by == @author.user && approval.decided_by == @reviewer &&
      approval.scheduled_by_id == @scheduler.user_id && approval.schedule_state == "scheduled"
    raise unless [ approval.submitted_by_id, approval.decided_by_id, approval.scheduled_by_id ].uniq.size == 3
    raise unless Broadcast.count == 1 && DraftProposal.none? && SolidQueue::Job.none? && Delivery.none? && DeliveryAttempt.none?
    raise unless @arrivals.empty? && @release.empty?
  end

  private

  def user(name)
    password = SecureRandom.hex(24)
    TestLogAudit.watch(:password, password)
    User.create!(email_address: "#{name}@example.test", password: password)
  end

  def together(label, *keys)
    workers = keys.map do |key|
      Thread.new do
        Thread.current.report_on_exception = false
        yield key
      end
    end
    begin
      2.times { raise unless @arrivals.pop(timeout: 12) == label }
    ensure
      2.times { @release << label }
    end
    workers.map(&:value)
  ensure
    workers&.each { |worker| worker.join(20) }
  end

  # Every request is pinned to the ephemeral server. No proxy or redirects.
  def send_local(request, status = 200)
    reply = Net::HTTP.start(@origin.host, @origin.port, nil, read_timeout: 20) { |http| http.request(request) }
    raise unless reply.code.to_i == status
    reply
  end

  def authorize(callback)
    resource = "#{@origin}/mcp"
    metadata = "/.well-known/oauth-protected-resource/mcp"
    challenge = send_local(Net::HTTP::Post.new("/mcp"), 401)
    raise unless challenge["www-authenticate"].include?(%(resource_metadata="#{@origin}#{metadata}"))
    protected = JSON.parse(send_local(Net::HTTP::Get.new(metadata)).body)
    raise unless protected["resource"] == resource && protected["authorization_servers"] == [ @origin.to_s ]
    doc = JSON.parse(send_local(Net::HTTP::Get.new("/.well-known/oauth-authorization-server")).body)
    raise unless doc["issuer"] == @origin.to_s && doc["code_challenge_methods_supported"].include?("S256")
    { registration: "register", authorization: "authorize", token: "token" }.each do |field, path|
      raise unless doc["#{field}_endpoint"] == "#{@origin}/oauth/#{path}"
    end
    scope = "mcp:read mcp:write"
    registration = Net::HTTP::Post.new("/oauth/register", "Content-Type" => "application/json")
    registration.body = JSON.generate(client_name: "Local concurrent check", redirect_uris: [ callback ], scope: scope)
    id = JSON.parse(send_local(registration, 201).body).fetch("client_id")
    state = SecureRandom.hex(24)
    verifier = SecureRandom.urlsafe_base64(48)
    shared = { client_id: id, redirect_uri: callback, resource: resource }
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    query = URI.encode_www_form(shared.merge(scope: scope, state: state, response_type: "code",
      code_challenge: challenge, code_challenge_method: "S256"))
    code, returned = yield "#{@origin}/oauth/authorize?#{query}"
    raise unless returned == state
    exchange = Net::HTTP::Post.new("/oauth/token")
    exchange.set_form_data(shared.merge(code: code, grant_type: "authorization_code", code_verifier: verifier))
    grant = JSON.parse(send_local(exchange).body)
    raise unless grant.fetch("scope") == scope && !grant.key?("refresh_token")
    token = grant.fetch("access_token")
    TestLogAudit.watch(:native, token)
    TestLogAudit.watch(:verifier, verifier)
    token
  end

  def rpc(key, method, params, label = nil)
    id = SecureRandom.hex(8) unless method.start_with?("notifications/")
    request = Net::HTTP::Post.new("/mcp", "Authorization" => "Bearer #{key}", "MCP-Protocol-Version" => VERSION,
      "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream")
    request["X-Test-Pair"] = label if label
    request.body = JSON.generate({ jsonrpc: "2.0", id: id, method: method, params: params }.compact)
    return send_local(request, 202) unless id

    result = JSON.parse(send_local(request).body)
    raise unless result["id"] == id && result["jsonrpc"] == "2.0"
    result.fetch("result")
  end

  def call(key, name, arguments, label = nil)
    result = rpc(key, "tools/call", { name: name, arguments: arguments }, label)
    data = result.fetch("structuredContent")
    raise unless data == JSON.parse(result.fetch("content").sole.fetch("text")) && !!result["isError"] == data.key?("code")
    data
  end
end
