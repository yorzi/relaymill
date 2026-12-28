# frozen_string_literal: true

# Loaded only by mcp_server.rb in its empty, paused, disposable instance.
# Each acknowledgement follows a database check while the client waits.
class PackagedMcpTeam
  def initialize(passwords, node_operation)
    @node_operation = node_operation
    raise unless Rails.env.production? && Broadcasts.dispatch_paused? && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1"
    raise unless passwords.is_a?(Array) && passwords.size == 3 && passwords.uniq.size == 3 &&
      passwords.all? { |value| value.is_a?(String) && value.match?(/\A[a-f0-9]{48}\z/) }

    InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "operator@example.test",
      password: SecureRandom.hex(24), workspace_name: "Gallery")
    @gallery = Workspace.sole
    @studio = Workspace.create!(name: "Studio")
    @author, @scheduler, @reviewer = %w[author scheduler reviewer].zip(passwords).map do |name, password|
      reviewer = name == "reviewer"
      user = User.create!(email_address: "#{name}@example.test", password:, locale: reviewer ? "zh-CN" : "en")
      member = @gallery.memberships.create!(user:, role: reviewer ? "viewer" : "editor", approver: reviewer)
      @studio.memberships.create!(user:, role: "editor") unless reviewer
      member
    end
    @draft = draft
    @at = @draft.reload.scheduled_at.utc
    transitions = @transitions = Queue.new
    BroadcastApproval.after_update_commit do
      transitions << id if saved_change_to_schedule_state?(from: nil, to: "scheduled")
    end
  end

  def members
    [ @gallery.id, @studio.id ]
  end

  def run!(control, requests)
    yield "team-preview"
    control.puts JSON.generate(workspace_id: @gallery.id, broadcast_id: @draft.id, segmented: false)
    raise unless STDIN.gets(64) == "preview\n" && BroadcastApproval.none?
    check_protocol(requests.dup)
    author = verify_grant!(@author, "submit")
    control.puts "preview"

    yield "team-submission"
    submitted = STDIN.gets(64)
    approval = BroadcastApproval.sole
    raise unless submitted == "submitted #{approval.id}\n" && approval.broadcast_id == @draft.id &&
      approval.submitted_by_id == @author.user_id && approval.status == "pending" && !approval.decided_by_id &&
      !approval.schedule_state && !approval.scheduled_by_id
    verify_time!(approval)
    offset = requests.length
    control.puts "submitted"

    yield "team-pending"
    raise unless STDIN.gets(64) == "pending\n" && approval.reload.status == "pending" && !approval.schedule_state
    check_protocol(requests.drop(offset))
    scheduler = verify_grant!(@scheduler, "schedule")
    raise unless McpToken.active.count == 2 && Doorkeeper::Application.count == 2 &&
      Doorkeeper::AccessGrant.count == 2 && Doorkeeper::AccessToken.count == 2 &&
      author.oauth_access_token.application_id != scheduler.oauth_access_token.application_id
    control.puts "pending"

    yield "team-approved"
    raise unless STDIN.gets(64) == "approved\n" && approval.reload.status == "approved" &&
      approval.decided_by_id == @reviewer.user_id && approval.decided_at && !approval.schedule_state
    verify_time!(approval)
    overdue = overdue_control
    control.puts JSON.generate(workspace_id: @gallery.id, broadcast_id: overdue.broadcast_id, approval_id: overdue.id)

    yield "team-review"
    raise unless STDIN.gets(64) == "review\n" && !approval.reload.schedule_state && !overdue.reload.schedule_state &&
      overdue.status == "approved" && @transitions.empty?
    control.puts "review"

    yield "team-scheduled"
    raise unless STDIN.gets(64) == "scheduled\n" && @transitions.size == 1 && @transitions.pop == approval.id
    verify_time!(approval)
    due = -> { BroadcastApproval.due(@at).exists?(id: approval.id) }
    raise unless due.call && !BroadcastApproval.due(@at - 1.second).exists?(id: approval.id) &&
      approval.schedule_state == "scheduled" && approval.scheduled_by_id == @scheduler.user_id &&
      approval.submitted_by_id == @author.user_id && approval.decided_by_id == @reviewer.user_id
    before = approval.attributes
    control.puts JSON.generate(approval: approval.id, timestamp: @at.iso8601(6), grant: scheduler.id)

    yield "team-revoked"
    raise unless STDIN.gets(64) == "revoked\n" && scheduler.reload.revoked_at && scheduler.oauth_access_token.revoked? &&
      McpToken.active.sole == author && approval.reload.attributes == before && due.call
    verify_time!(approval)
    control.puts "revoked"

    yield "team-finish"
    command = STDIN.gets(64)
    raise unless [ "finish\n", "withdrawn\n" ].include?(command)
    raise unless approval.reload.status == "revoked" &&
      approval.revoked_by_id == @reviewer.user_id && approval.revoked_at && !due.call
    verify_time!(approval)
    history = %w[submitted_by_id decided_by_id decided_at scheduled_by_id schedule_state]
    raise unless approval.attributes.slice(*history) == before.slice(*history) && McpToken.active.sole == author
    if command == "withdrawn\n"
      yield "team-revisit"
      withdrawn = approval.attributes
      control.puts "withdrawn"
      raise unless STDIN.gets(64) == "finish\n" && approval.reload.attributes == withdrawn &&
        McpToken.active.sole == author && !due.call
      verify_time!(approval)
    end
    raise unless overdue.reload.status == "approved" && !overdue.schedule_state && !overdue.scheduled_by_id && @transitions.empty?
    raise unless Broadcast.count == 2 && BroadcastApproval.count == 2 && DraftProposal.none? &&
      Broadcasts.dispatch_paused? && SolidQueue::Job.none? && Delivery.none? && DeliveryAttempt.none?
  end

  private

    def verify_time!(approval)
      raise unless approval.reload.intent.fetch("scheduled_at_iso8601") == @at.iso8601(6) && approval.broadcast.scheduled_at == @at
    end

    def verify_grant!(member, operation)
      grant = check_role(member, "editor", operation)
      access = grant.oauth_access_token
      client = Doorkeeper::Application.find(access.application_id)
      code = Doorkeeper::AccessGrant.where(application_id: client.id).sole
      origin = ENV.fetch("RELAYMILL_MCP_ORIGIN")
      check_client(client, origin, operation, @node_operation)
      raise unless code.revoked? && code.code_challenge_method == "S256" && code.redirect_uri == client.redirect_uri
      raise unless access.expires_in == 900 && access.accessible?
      [ code, access ].each do |record|
        check_choice(record, operation)
        raise unless record.resource_owner_id == member.user_id && record.membership_id == member.id &&
          record.workspace_id == @gallery.id && record.resource == "#{origin}/mcp"
      end
      grant
    end

    def draft
      channel = @gallery.configure_ses!(region: "eu-west-1", from_address: "studio@example.test",
        access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
      item = @gallery.broadcasts.create!(name: "Winter", topic: "notes", channel_type: "email",
        subject: "Studio", body_markdown: "Synthetic copy", scheduled_at: 1.hour.from_now, channel_account: channel)
      contact = @gallery.contacts.build(name: "Alder", locale: "en")
      identity = contact.build_identity(channel_type: "email", address: "alder@example.test")
      contact.save!
      identity.update!(subscribed: true)
      identity.marketing_permissions.create!(recorded_by: @author.user, topic: "notes", source: "Synthetic signup",
        granted_at: 1.day.ago, address_version: identity.address_version)
      item.add_recipient!(contact_id: contact.id, identity_id: identity.id)
      item
    end

    def overdue_control
      past = @draft.reload.dup
      past.update!(name: "Overdue", scheduled_at: 1.minute.ago)
      recipient = @draft.broadcast_recipients.sole
      past.add_recipient!(contact_id: recipient.contact_id, identity_id: recipient.channel_identity_id)
      approval = BroadcastApproval.submit!(past, @author.user)
      raise unless approval.decide!(@reviewer.user, "approved") == :ok

      approval
    end
end
