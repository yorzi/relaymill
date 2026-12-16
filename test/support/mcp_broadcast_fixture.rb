# frozen_string_literal: true

# Only the disposable test endpoint receives a per-token operation grant.
# A request argument or client metadata cannot supply it.
class McpBroadcastFixture
  def initialize
    raise "Test only" unless Rails.env.test? && Broadcasts.dispatch_paused?

    @grants = {}
  end

  def allow(token, action)
    @grants[[ token.id, action ]] = true
  end

  def broadcast_allowed?(token, action)
    @grants.fetch([ token.id, action ], false)
  end

  def endpoint
    tools = [ McpEndpoint::PreviewBroadcastApproval, McpEndpoint::RequestBroadcastApproval, McpEndpoint::ScheduleBroadcast ]
    McpEndpoint.new(MCP::Server.new(name: "relaymill", tools: tools, server_context: self))
  end

  def exercise!(client, member, other)
    raise unless client.tools.map(&:name).sort == %w[preview_broadcast_approval request_broadcast_approval schedule_broadcast]
    draft = self.class.draft(member)
    args = { workspace_id: member.workspace_id, broadcast_id: draft.id }
    call = lambda do |code, **changes|
      reply = client.call_tool(name: "schedule_broadcast", arguments: args.merge(changes)).fetch("result")
      data = reply.fetch("structuredContent")
      raise unless data == JSON.parse(reply.fetch("content").sole.fetch("text"))
      if code
        raise unless reply["isError"] && data == { "code" => code }
      else
        raise if reply["isError"] || data != { "approval_id" => args[:approval_id], "state" => "scheduled" }
      end
    end

    call.call("action_not_granted")
    token = McpToken.active.where(membership: member).sole
    allow(token, :submit)
    approval = submit!(client, draft, args)
    args[:approval_id] = approval.id
    call.call("action_not_granted")
    allow(token, :schedule)
    call.call("unavailable", workspace_id: other.workspace_id)
    call.call("confirmation_required")
    args[:confirm_all_contacts] = true
    call.call("approval_required")
    reviewer = User.create!(email_address: "review-#{member.id}@example.test", password: SecureRandom.hex(16))
    member.workspace.memberships.create!(user: reviewer, role: "viewer", approver: true)
    raise unless approval.decide!(reviewer, "approved") == :ok
    call.call("confirmation_required", confirm_all_contacts: false)
    raise unless approval.reload.schedule_state.nil?
    2.times { call.call(nil) }
    raise unless approval.reload.schedule_state == "scheduled" && approval.scheduled_by_id == member.user_id
    raise unless approval.revoke!(reviewer) == :ok
    call.call("approval_required")
  end

  def submit!(client, draft, args)
    preview = client.call_tool(name: "preview_broadcast_approval", arguments: args).fetch("result")
    data = preview.fetch("structuredContent")
    raise unless data.keys.sort == %w[count requires_confirmation review_digest] && data["count"] == 1 && data["requires_confirmation"]
    raise unless draft.broadcast_approvals.empty?
    submit = lambda do |confirm|
      client.call_tool(name: "request_broadcast_approval", arguments: args.merge(
        review_digest: data["review_digest"], confirm_all_contacts: confirm)).fetch("result")
    end
    raise unless submit.call(false).dig("structuredContent", "code") == "confirmation_required"
    raise unless draft.broadcast_approvals.reload.empty?
    result = submit.call(true).fetch("structuredContent")
    approval = draft.broadcast_approvals.reload.sole
    raise unless result == { "approval_id" => approval.id, "state" => "pending" }
    raise unless submit.call(true).dig("structuredContent", "code") == "review_active"
    raise unless approval.reload.status == "pending" && approval.schedule_state.nil?
    approval
  end

  def self.draft(member, segment: nil)
    workspace = member.workspace
    channel = workspace.configure_ses!(region: "eu-west-1", from_address: "studio@example.test",
      access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
    draft = workspace.broadcasts.create!(name: "Winter", topic: "notes", channel_type: "email", segment: segment,
      subject: "Studio", body_markdown: "Synthetic copy", scheduled_at: 1.hour.from_now, channel_account: channel)
    contact = workspace.contacts.build(name: "Alder", locale: "en")
    identity = contact.build_identity(channel_type: "email", address: "alder@example.test")
    contact.save!
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(recorded_by: member.user, topic: "notes", source: "Synthetic signup",
      granted_at: 1.day.ago, address_version: identity.address_version)
    draft.add_recipient!(contact_id: contact.id, identity_id: identity.id) unless segment
    draft
  end
end
