module McpTokensHelper
  # A single active grant must cover the operation. The endpoint checks
  # that grant and the saved broadcast again when the client calls it.
  def mcp_broadcast_granted?(operation)
    return false unless request.get? && current_membership.role.in?(%w[admin editor])
    return false if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

    issuer = McpOauth.issuer(request)
    grants = McpToken.active.where(membership: current_membership, writable: true)
    grants = grants.where(operation == :submit ? { broadcast_submission: true } : { broadcast_scheduling: true })
    grants.preload(:membership, oauth_access_token: :application).any? do |token|
      access = token.oauth_access_token
      token.broadcast_allowed?(operation) && (!access || (issuer && access.accessible? && access.application.issuer == issuer))
    end
  end

  def mcp_draft_reference?(draft, audience)
    return false unless draft.subject.present? && draft.body_markdown.present? && draft.channel_account
    return false unless mcp_broadcast_granted?(:submit)
    return false if draft.channel_account.diagnostic_only? || draft.broadcast_approvals.current.exists?

    audience ? audience.ready? : draft.broadcast_recipients.exists?
  end

  def native_mcp_access_hint
    return t("mcp_access.native_disabled") if ENV["RELAYMILL_MCP_ORIGIN"].blank?

    t(McpOauth.issuer(request) ? "mcp_access.native_available" : "mcp_access.native_unavailable")
  end

  # Discovery keeps the original pair of tools for compatibility, even
  # when the token only has one of the corresponding scopes.
  def callable_mcp_tools(token)
    mcp_tool_groups(read: token.read_allowed?, write: token.write_allowed?,
      submit: token.broadcast_allowed?(:submit), schedule: token.broadcast_allowed?(:schedule)).values.flatten
  end

  def mcp_tool_groups(read:, write:, submit:, schedule:)
    groups = {}
    groups[:read] = [ McpEndpoint::Summary.tool_name ] if read
    groups[:write] = [ McpEndpoint::Suggest.tool_name ] if write
    if submit
      groups[:submit] = [ McpEndpoint::PreviewBroadcastApproval.tool_name, McpEndpoint::RequestBroadcastApproval.tool_name ]
    end
    groups[:schedule] = [ McpEndpoint::ScheduleBroadcast.tool_name ] if schedule
    groups
  end
end
