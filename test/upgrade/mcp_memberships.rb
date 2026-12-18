# frozen_string_literal: true

# Loaded only by the isolated four-store rehearsal. Both branches begin
# with the same two editors. The old fallback lacks both later decisions.
module McpMemberships
  module_function

  def verify!(phase)
    seed! if phase == "seed"
    retained = Workspace.find_by!(name: "Access review").memberships.sole
    returning = Workspace.find_by!(name: "Team").memberships.sole
    raise unless retained.user_id == returning.user_id && returning.role == "editor"
    if %w[seed upgrade fallback].include?(phase)
      [ retained, returning ].each { |member| check_editor!(member) }
      raise unless Session.sole.user == retained.user
      return if phase == "seed"

      retained.update!(role: "viewer")
      workspace = returning.workspace
      previous_id = returning.id
      returning.destroy!
      returning = workspace.memberships.create!(user: retained.user, role: "editor")
      raise if returning.id == previous_id
      Session.sole.destroy!
    end

    raise unless retained.role == "viewer" && Session.none?
    raise unless Doorkeeper::AccessGrant.sole.membership_id == retained.id
    raise unless Doorkeeper::AccessToken.sole.membership_id == retained.id
    raise unless McpToken.count == 2 && McpToken.active.count == 2
    raise unless McpToken.active.where(oauth_access_token_id: nil).one?
    McpToken.active.each do |token|
      raise unless token.membership_id == retained.id && token.read_allowed? && !token.write_allowed?
      native = token.oauth_access_token_id.present?
      raise unless token.broadcast_submission? == !native && token.broadcast_scheduling? == native
      raise if token.broadcast_allowed?(:submit) || token.broadcast_allowed?(:schedule)
    end

    check_pending!(retained, detached: false)
    check_pending!(returning, detached: true)
    raise unless DraftProposal.count == 4 && BroadcastApproval.none?
  end

  def seed!
    McpToken.active.each do |token|
      DraftProposal.suggest!(token.membership, source: "mcp", token: token, request_id: "review", topic: "news",
        subject: "Newsletter", body_markdown: "Sample")
    end
  end

  def check_editor!(member)
    tokens = McpToken.active.where(membership: member)
    raise unless member.role == "editor" && tokens.count == 2
    raise unless tokens.where(oauth_access_token_id: nil).one?
    raise unless Doorkeeper::AccessGrant.where(membership_id: member.id).sole.accessible?
    raise unless Doorkeeper::AccessToken.where(membership_id: member.id).sole.accessible?
    tokens.each do |token|
      raise unless token.read_allowed? && token.write_allowed?
      native = token.oauth_access_token_id.present?
      raise unless token.broadcast_allowed?(:submit) == !native && token.broadcast_allowed?(:schedule) == native
      raise unless DraftProposal.where(mcp_token: token, membership: member).one?
    end
  end

  def check_pending!(member, detached:)
    rows = DraftProposal.where(workspace_id: member.workspace_id)
    raise unless rows.count == 2
    rows.each do |row|
      raise unless row.membership_id == (detached ? nil : member.id) && row.mcp_token_id.nil? == detached
      begin
        row.resolve!(member, confirm: true)
        raise "Old suggestion accepted"
      rescue DraftProposal::Unavailable
        raise unless row.reload.confirmed_at.nil? && row.broadcast_id.nil?
      end
    end
  end
end
