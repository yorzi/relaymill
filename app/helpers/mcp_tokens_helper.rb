module McpTokensHelper
  # Discovery keeps the original pair of tools for compatibility, even
  # when the token only has one of the corresponding scopes.
  def callable_mcp_tools(token)
    tools = []
    tools << McpEndpoint::Summary if token.read_allowed?
    tools << McpEndpoint::Suggest if token.write_allowed?
    if token.broadcast_allowed?(:submit)
      tools.push(McpEndpoint::PreviewBroadcastApproval, McpEndpoint::RequestBroadcastApproval)
    end
    tools << McpEndpoint::ScheduleBroadcast if token.broadcast_allowed?(:schedule)
    tools.map(&:tool_name)
  end
end
