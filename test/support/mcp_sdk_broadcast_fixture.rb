# frozen_string_literal: true

require_relative "mcp_broadcast_fixture"
require_relative "mcp_local_client"
require_relative "mcp_team_browser"

# Separate native applications for the author and scheduler. The reviewer
# only uses the UI. All three users and both workspaces are disposable.
class McpSdkBroadcastFixture
  def initialize(origin, segmented:, node_operation:)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    @node_operation = node_operation
    @origin = origin
    @workspace = Workspace.create!(name: "Gallery")
    @other = Workspace.create!(name: "Studio")
    @logins = {}
    @author = member("author")
    @scheduler = member("scheduler")
    @reviewer = member("reviewer", reviewer: true)
    if segmented
      segment = @workspace.segments.create!(name: "English",
        predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] })
    end
    @draft = McpBroadcastFixture.draft(@author, segment:)
    @scheduled_at = @draft.reload.scheduled_at.utc
  end

  def exercise!(observed, &phase)
    @observed = observed
    phase.call("SDK submission and confirmation")
    grant(@author, :submit) { |client| submit!(client) }

    transitions = Queue.new
    BroadcastApproval.after_update_commit do
      transitions << id if saved_change_to_schedule_state?(from: nil, to: "scheduled")
    end
    phase.call("SDK scheduling before approval")
    grant(@scheduler, :schedule) { |client| schedule!(client, &phase) }

    phase.call("SDK broadcast side effects")
    raise unless transitions.size == 1 && transitions.pop == @approval.id
    raise unless @approval.reload.schedule_state == "scheduled" && @approval.scheduled_by_id == @scheduler.user_id
    raise unless !@replacement || @approval.snapshot == [ @replacement ]
    raise unless @approval.submitted_by_id == @author.user_id && @approval.decided_by_id == @reviewer.user_id
    raise unless [ @approval.submitted_by_id, @approval.decided_by_id, @approval.scheduled_by_id ].uniq.size == 3
    raise unless @overdue.reload.schedule_state.nil? && @overdue.scheduled_by_id.nil?
    raise unless Broadcast.count == 2 && BroadcastApproval.count == 2 && DraftProposal.none?
    raise unless Broadcasts.dispatch_paused? && SolidQueue::Job.none? && Delivery.none? && DeliveryAttempt.none?
    raise unless McpToken.active.count == 2 && Doorkeeper::Application.count == 2
    raise unless Doorkeeper::AccessToken.count == 2 && Doorkeeper::AccessToken.distinct.count(:application_id) == 2
    raise unless Doorkeeper::AccessGrant.count == 2 && Doorkeeper::AccessGrant.where(revoked_at: nil).none?

    verify_withdrawal!(&phase)
  end

  private

  def verify_time!
    raise unless @approval.reload.intent.fetch("scheduled_at_iso8601") == @scheduled_at.iso8601(6)
    raise unless @approval.broadcast.scheduled_at == @scheduled_at
  end

  def verify_withdrawal!
    verify_time!
    before = @approval.attributes
    due = -> { BroadcastApproval.due(@scheduled_at).exists?(id: @approval.id) }
    raise unless due.call
    raise if BroadcastApproval.due(@scheduled_at - 1.second).exists?(id: @approval.id)

    author = McpToken.active.where(membership: @author).sole
    scheduler = McpToken.active.where(membership: @scheduler).sole
    yield "scheduler revokes access in Chromium"
    target = { approval: @approval.id, timestamp: @scheduled_at.iso8601(6) }
    McpTeamBrowser.check!(@origin, target.merge(action: "revoke", grant: scheduler.id), login(@scheduler))
    raise unless scheduler.oauth_access_token.reload.revoked? && McpToken.active.sole == author
    raise unless due.call && @approval.reload.attributes == before

    verify_time!
    yield "reviewer withdraws approval in Chromium"
    McpTeamBrowser.check!(@origin, target.merge(action: "withdraw"), login(@reviewer))
    fields = %w[submitted_by_id decided_by_id scheduled_by_id schedule_state decided_at]
    raise unless @approval.reload.status == "revoked" && @approval.revoked_by_id == @reviewer.user_id
    raise unless @approval.attributes.slice(*fields) == before.slice(*fields) && McpToken.active.sole == author

    yield "scheduler revisits the withdrawn request in Chromium"
    withdrawn = @approval.attributes
    McpTeamBrowser.check!(@origin, target.merge(action: "revisit"), login(@scheduler))
    raise unless @approval.reload.attributes == withdrawn && McpToken.active.sole == author
    verify_time!
    raise if due.call || @overdue.reload.schedule_state || @overdue.scheduled_by_id
    raise unless Broadcasts.dispatch_paused? && SolidQueue::Job.none? && Delivery.none? && DeliveryAttempt.none?
  end

  def member(name, reviewer: false)
    password = SecureRandom.hex(24)
    user = User.create!(email_address: "#{name}@example.test", password:, locale: reviewer ? "zh-CN" : "en")
    TestLogAudit.watch(:password, password)
    @logins[user.id] = [ user.email_address, password ]
    membership = @workspace.memberships.create!(user:, role: reviewer ? "viewer" : "editor", approver: reviewer)
    @other.memberships.create!(user:, role: "editor") unless reviewer
    membership
  end

  def grant(actor, operation)
    sdk = @node_operation == operation ? :node : :python
    mode = sdk == :node ? operation : "invoke_#{operation}"
    choice = sdk == :node ? "node_#{operation}" : operation
    start = @observed.size
    McpLocalClient.with_sdk(@origin, nil, @workspace.id, @other.id, sdk:, operation: mode) do |client, url|
      McpLocalClient.browser!(@origin, @workspace.id, *login(actor), url:, operation: choice)
      client.puts "broadcast" if sdk == :node
      yield client
    end
    check_oauth!(@observed.drop(start), sdk)
    issued = McpToken.active.where(membership: actor).sole
    name = sdk == :node ? "Local Node SDK" : "Local Python SDK"
    raise unless issued.oauth_access_token.application.name == name
    raise unless issued.oauth_access_token.expires_in == 900 && issued.workspace_id == @workspace.id
    raise unless issued.broadcast_allowed?(:submit) == (operation == :submit) &&
      issued.broadcast_allowed?(:schedule) == (operation == :schedule)
  end

  def check_oauth!(requests, sdk)
    # The pinned TypeScript client repeats discovery when exchanging the code.
    reads = sdk == :node ? 2 : 1
    %w[/.well-known/oauth-protected-resource/mcp /.well-known/oauth-authorization-server].each do |path|
      raise unless requests.count([ "GET", path, 200 ]) == reads
    end
    expected = [ [ "POST", "/oauth/register", 201 ], [ "POST", "/oauth/authorize", 303 ], [ "POST", "/oauth/token", 200 ] ]
    raise unless requests.select { |method, path, _| method == "POST" && path.start_with?("/oauth/") } == expected
  end

  def login(actor)
    @logins.fetch(actor.user_id)
  end

  def submit!(client)
    client.puts JSON.generate(workspace_id: @workspace.id, broadcast_id: @draft.id, segmented: @draft.segment_id.present?)
    raise unless client.gets(16) == "preview\n" && BroadcastApproval.none?
    if @draft.segment_id
      replace_reader!
      client.puts "changed"
      raise unless client.gets(16) == "refreshed\n" && BroadcastApproval.none?
    end
    client.puts "confirm"
    id = client.gets(32)
    @approval = BroadcastApproval.sole
    raise unless id == "#{@approval.id}\n" && @approval.broadcast_id == @draft.id
    verify_time!
    raise unless @approval.status == "pending" && @approval.decided_by_id.nil? && @approval.schedule_state.nil?
  end

  # Keep the count and draft unchanged between the two SDK previews.
  def replace_reader!
    @workspace.contacts.sole.update!(locale: "zh-CN")
    contact = @workspace.contacts.build(name: "Birch", locale: "en")
    identity = contact.build_identity(channel_type: "email", address: "birch@example.test")
    contact.save!
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(recorded_by: @author.user, topic: "notes", source: "Synthetic signup",
      granted_at: 1.day.ago, address_version: identity.address_version)
    @replacement = [ contact.id, identity.id, identity.address_version ].map(&:to_s)
  end

  def schedule!(client)
    client.puts JSON.generate(workspace_id: @workspace.id, broadcast_id: @draft.id, approval_id: @approval.id,
      segmented: @draft.segment_id.present?)
    raise unless client.gets(16) == "pending\n" && @approval.reload.status == "pending" && @approval.schedule_state.nil?
    yield "independent reviewer in Chromium"
    McpTeamBrowser.check!(@origin, @approval.id, login(@author), login(@reviewer))
    raise unless @approval.reload.status == "approved" && @approval.decided_by_id == @reviewer.user_id

    verify_time!
    yield "overdue and future schedules"
    @overdue = overdue_control
    client.puts JSON.generate(workspace_id: @workspace.id, broadcast_id: @overdue.broadcast_id, approval_id: @overdue.id)
    raise unless client.gets(16) == "review\n" && @overdue.reload.status == "approved"
    raise unless @overdue.schedule_state.nil? && @approval.reload.schedule_state.nil?
    client.puts "confirm"
  end

  # An independently prepared, already approved control. Never advance the
  # SDK clock or change the time on the version approved in the browser.
  def overdue_control
    past = @draft.reload.dup
    past.update!(name: "Overdue", scheduled_at: 1.minute.ago)
    unless past.segment_id
      recipient = @draft.broadcast_recipients.sole
      past.add_recipient!(contact_id: recipient.contact_id, identity_id: recipient.channel_identity_id)
    end
    approval = BroadcastApproval.submit!(past, @author.user)
    raise unless approval.decide!(@reviewer.user, "approved") == :ok

    approval
  end
end
