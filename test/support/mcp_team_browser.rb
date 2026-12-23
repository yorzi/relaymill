# frozen_string_literal: true

require "json"
require "open3"

# Only the disposable users sign in. Neither MCP client receives a
# browser login, and Chromium receives no personal or OAuth token.
module McpTeamBrowser
  def self.check!(origin, target, *logins)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    input = JSON.generate([ origin, target, *logins ])
    settings = ENV.to_h.slice("PATH", "HOME", "TMPDIR", "PLAYWRIGHT_BROWSERS_PATH")
    output, _, status = Open3.capture3(settings, "node", File.join(__dir__, "mcp_team.mjs"),
      stdin_data: input, unsetenv_others: true)
    raise unless status.success? && output == "ok\n"
  end
end
