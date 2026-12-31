# frozen_string_literal: true

require "open3"
require_relative "mcp_loopback_client"

# Expected methods are deliberately independent of both the view helper
# and the endpoint registry. Use one live token at a time on this host.
class McpGrantFixture
  include McpLoopbackClient

  METHODS = {
    read: %w[workspace_summary], write: %w[suggest_email_draft],
    submit: %w[preview_broadcast_approval request_broadcast_approval], schedule: %w[schedule_broadcast]
  }.freeze
  PERSONAL = [ %i[read], %i[read write], %i[read write submit], %i[read write schedule], %i[read write submit schedule] ].freeze
  NATIVE = (PERSONAL + [ %i[write], %i[write schedule] ]).freeze

  attr_reader :lists, :definitions

  def initialize(origin, member, browser, check_sdks: false)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused? && McpToken.none?
    use_loopback(origin)
    @member, @browser = member, browser
    @check_sdks = check_sdks
    @lists = @definitions = 0
    @path = Rails.application.routes.url_helpers.workspace_mcp_tokens_path(member.workspace)
    @draft = McpBroadcastFixture.draft(member)
  end

  def verify!(callback, consent)
    remaining = 3
    { personal: PERSONAL, native: NATIVE }.each do |kind, cases|
      cases.each do |choices|
        # Six extra SDK sessions per grant. Keep each batch below the host's
        # 120 requests per IP per minute, without changing the application.
        if @check_sdks && remaining.zero?
          sleep(60 - Time.now.to_i % 60)
          remaining = 3
        end
        remaining -= 1
        name = "#{kind} #{choices.join('+')}"
        yield "#{name} issuance"
        key = if kind == :personal
          issue_personal(choices)
        else
          scope = (choices & %i[read write]).map { |item| "mcp:#{item}" }.join(" ")
          authorize(callback, scope: scope) do |url|
            consent.call(url, ->(form) { selection(form, choices, native: true) })
          end
        end
        yield "#{name} inventory"
        initialize_client(key)
        inventory(key, choices)
        yield "#{name} operations"
        exercise(key, choices)
        yield "#{name} role change"
        @member.update!(role: "viewer")
        inventory(key, choices & [ :read ])
        @member.update!(role: "editor")
        inventory(key, choices)
        yield "#{name} revocation"
        McpToken.active.sole.revoke!
        rpc(key, "tools/list", {}, status: 401)
        raise unless page.css(".mcp-tools").empty?
      end
    end
    raise unless lists == 3 * (PERSONAL.size + NATIVE.size)
    raise unless DraftProposal.count == 10 && Broadcast.count == 1 && BroadcastApproval.none? && SolidQueue::Job.none?
    raise unless Delivery.none? && DeliveryAttempt.none? && McpToken.active.none?
    raise unless Doorkeeper::AccessGrant.count == NATIVE.size && Doorkeeper::AccessGrant.where(revoked_at: nil).none?
    raise unless Doorkeeper::AccessToken.count == NATIVE.size && Doorkeeper::AccessToken.where(revoked_at: nil).none?
  end

  private

  def page
    @browser.get(@origin.to_s + @path)
    raise unless @browser.last_response.status == 200
    Nokogiri::HTML(@browser.last_response.body)
  end

  def selection(form, choices, native:)
    preview = form.css(".mcp-tool-preview [data-permission]").filter_map do |row|
      row.at_css("dt").text if choices.map(&:to_s).include?(row["data-permission"])
    end
    raise unless preview.sort == METHODS.values_at(*choices).flatten.sort

    names = []
    names << "broadcast_submission" if !native || (%i[read write] - choices).empty?
    names << "broadcast_scheduling" if !native || choices.include?(:write)
    boxes = form.css(".mcp-choices input[type=checkbox]")
    raise unless boxes.map { |box| box["name"] } == names && boxes.none? { |box| box["checked"] }

    fields = {}
    fields["broadcast_submission"] = "1" if choices.include?(:submit)
    fields["broadcast_scheduling"] = "1" if choices.include?(:schedule)
    raise unless (fields.keys - names).empty?
    fields
  end

  def issue_personal(choices)
    form = page.at_css("form[data-controller=mcp-access]")
    fields = selection(form, choices, native: false)
    fields["access"] = choices.include?(:write) ? "write" : "read"
    fields["authenticity_token"] = form.at_css("input[name=authenticity_token]")["value"]
    @browser.post(@origin.to_s + @path, fields)
    raise unless @browser.last_response.status == 201
    saved = Nokogiri::HTML(@browser.last_response.body)
    key = saved.at_css("main code").text
    TestLogAudit.watch(:personal, key)
    raise unless displayed(saved) == METHODS.values_at(*choices).flatten.sort
    key
  end

  def displayed(document)
    document.css(".mcp-tools").sole.css("dt").map(&:text).sort
  end

  def inventory(key, choices)
    raise unless displayed(page) == METHODS.values_at(*choices).flatten.sort
    # Discovery preserves the base pair even when one or both calls lack scope.
    expected = METHODS.values_at(*(%i[read write] | choices)).flatten.sort
    result = rpc(key, "tools/list", {})
    tools = result.fetch("tools")
    raise unless tools.pluck("name").sort == expected
    if choices.include?(:schedule)
      schedule = tools.find { |tool| tool["name"] == "schedule_broadcast" }
      raise unless schedule.fetch("description").include?("approval_id")
      raise unless schedule.dig("inputSchema", "properties", "approval_id", "description").present?
    end
    verify_sdks(key, result) if @check_sdks
    @lists += 1
    @definitions += tools.size
  end

  # Each SDK opens a fresh connection at this role. Compare the entire decoded
  # result, including optional field descriptions, against the raw response.
  def verify_sdks(key, result)
    directory = Rails.root.join("tools/verify-mcp")
    commands = [ [ "python3", "-I", "-B", directory.join("discover.py").to_s ],
      [ "node", directory.join("discover.mjs").to_s ] ]
    commands.each do |command|
      output, errors, status = Open3.capture3({ "PATH" => ENV.fetch("PATH") }, *command,
        stdin_data: JSON.generate([ @origin.to_s, key ]), unsetenv_others: true)
      raise unless status.success? && errors.empty? && JSON.parse(output) == result
    end
  end

  def exercise(key, choices)
    workspace = { workspace_id: @member.workspace_id }
    counts = rpc(key, "tools/call", { name: "workspace_summary", arguments: workspace }, status: choices.include?(:read) ? 200 : 403)
    if counts
      raise unless JSON.parse(counts.fetch("content").sole.fetch("text")) == { "contacts" => 1, "segments" => 0, "broadcasts" => 1 }
    end
    copy = workspace.merge(request_id: "one", topic: "notes", subject: "Studio", body_markdown: "Synthetic draft")
    proposal = rpc(key, "tools/call", { name: "suggest_email_draft", arguments: copy }, status: choices.include?(:write) ? 200 : 403)
    if proposal
      result = JSON.parse(proposal.fetch("content").sole.fetch("text"))
      raise unless result == { "proposal_id" => DraftProposal.where(mcp_token: McpToken.active.sole).sole.id }
    end
    ids = workspace.merge(broadcast_id: @draft.id)
    if choices.include?(:submit)
      preview = call(key, "preview_broadcast_approval", ids)
      raise unless preview["count"] == 1 && preview["requires_confirmation"]
      request = ids.merge(review_digest: preview.fetch("review_digest"), confirm_all_contacts: false)
      raise unless call(key, "request_broadcast_approval", request) == { "code" => "confirmation_required" }
    end
    if choices.include?(:schedule)
      raise unless call(key, "schedule_broadcast", ids.merge(confirm_all_contacts: true)) == { "code" => "approval_required" }
    end
  end
end
