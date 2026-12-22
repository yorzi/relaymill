module McpTokensHelper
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
