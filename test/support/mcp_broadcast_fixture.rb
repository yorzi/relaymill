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
    McpEndpoint.new(MCP::Server.new(name: "relaymill", tools: [ McpEndpoint::ScheduleBroadcast ], server_context: self))
  end

  def exercise!(client, member, other)
    raise unless client.tools.map(&:name) == [ "schedule_broadcast" ]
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
    allow(McpToken.active.where(membership: member).sole, :schedule)
    call.call("unavailable", workspace_id: other.workspace_id)
    call.call("confirmation_required")
    args[:confirm_all_contacts] = true
    call.call("approval_required")
    approval = BroadcastApproval.submit!(draft, member.user)
    args[:approval_id] = approval.id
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
