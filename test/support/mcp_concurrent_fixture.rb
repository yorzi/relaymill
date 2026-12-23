# frozen_string_literal: true

require_relative "mcp_loopback_client"

# A second, SDK-independent client for the disposable host. Pair requests at
# Puma's entry point so that a serial test run cannot pass as concurrent.
class McpConcurrentFixture
  include McpLoopbackClient

  BASE = %w[suggest_email_draft workspace_summary].freeze

  def initialize(team_browser: false)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?
    @logins = {} if team_browser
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
    use_loopback(origin)
    @author, @scheduler = author, scheduler
    native = authorize(callback, &consent)
    [ personal, native ].each { |key| initialize_client(key) }

    submit, schedule = together("list", personal, native) do |key|
      rpc(key, "tools/list", {}, "list").fetch("tools").pluck("name").sort
    end
    raise unless submit == (%w[preview_broadcast_approval request_broadcast_approval] + BASE).sort
    raise unless schedule == ([ "schedule_broadcast" ] + BASE).sort

    draft = McpBroadcastFixture.draft(author)
    ids = { workspace_id: author.workspace_id, broadcast_id: draft.id }
    if @logins
      browser_check!(ids, @logins.fetch("author"))
      raise unless draft.reload.subject == "Studio" && BroadcastApproval.none?
    end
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
    if @logins
      @reviewer.update!(locale: "zh-CN")
      browser_check!(approval.id, @logins.fetch("author"), @logins.fetch("reviewer"))
      raise unless approval.reload.status == "approved" && approval.decided_by == @reviewer && approval.schedule_state.nil?
    else
      raise unless approval.decide!(@reviewer, "approved") == :ok
    end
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

  # The scheduler is the member who chose the native app in the test browser.
  # Exercise the workspace form on the very approval created by the two calls.
  def review_after_revocation!(browser)
    routes = Rails.application.routes.url_helpers
    workspace = @scheduler.workspace
    token = McpToken.active.find_by!(membership: @scheduler)
    author_token = McpToken.active.find_by!(membership: @author)
    approval = BroadcastApproval.sole
    original = approval.attributes
    time = approval.broadcast.scheduled_at
    path = routes.workspace_mcp_tokens_path(workspace)
    action = routes.workspace_mcp_token_path(workspace, token)
    guide = routes.workspace_guide_path(workspace, anchor: "scheduled-broadcasts")

    # Consent selected the second membership for the app, while the website
    # still shows the first workspace. Use its normal workspace switcher.
    home = local_page(browser, routes.root_path)
    switch = home.css(".home-switch form").sole
    submit_form(browser, switch, routes.select_workspace_path(workspace), routes.root_path)
    page = local_page(browser, path)
    form = page.css("li form").sole
    raise unless form.at_css("button")["aria-describedby"] == "schedule-reminder"
    raise unless form.at_css("input[name=_method]")["value"] == "delete"
    submit_form(browser, form, action, path)

    confirmation = local_page(browser, path)
    link = confirmation.css("[role=status] #schedule-reminder a").sole
    raise unless link["href"] == guide && confirmation.css("li form").empty?
    waiting = local_page(browser, guide.split("#").first).css("#scheduled-broadcasts li").sole
    raise unless waiting.at_css("a")["href"] == routes.workspace_broadcast_approval_path(workspace, approval.broadcast_id, approval)
    raise unless Time.iso8601(waiting.at_css("time")["datetime"]).to_i == time.to_i
    raise unless token.reload.revoked_at && token.oauth_access_token.revoked?
    raise unless McpToken.active.sole == author_token && BroadcastApproval.sole.attributes == original
    raise unless approval.broadcast.reload.scheduled_at == time && SolidQueue::Job.none? && Delivery.none? && DeliveryAttempt.none?
  end

  private

  def submit_form(browser, form, action, destination)
    raise unless form["action"] == action && form["method"] == "post"
    fields = form.css("input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
    browser.post(@origin.to_s + action, fields)
    raise unless browser.last_response.status == 303 && browser.last_response.location == @origin.to_s + destination
  end

  def local_page(browser, path)
    browser.get(@origin.to_s + path)
    raise unless browser.last_response.status == 200
    Nokogiri::HTML(browser.last_response.body)
  end

  def user(name)
    password = SecureRandom.hex(24)
    TestLogAudit.watch(:password, password)
    actor = User.create!(email_address: "#{name}@example.test", password: password)
    @logins[name] = [ actor.email_address, password ] if @logins
    actor
  end

  # Only the disposable users sign in. Neither MCP client receives a
  # browser login, and Chromium receives no personal or OAuth token.
  def browser_check!(target, *logins)
    require "open3"
    input = JSON.generate([ @origin.to_s, target, *logins ])
    settings = ENV.to_h.slice("PATH", "HOME", "TMPDIR", "PLAYWRIGHT_BROWSERS_PATH")
    output, _, status = Open3.capture3(settings, "node", File.join(__dir__, "mcp_team.mjs"),
      stdin_data: input, unsetenv_others: true)
    raise unless status.success? && output == "ok\n"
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
end
