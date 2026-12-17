# frozen_string_literal: true

require "open3"
require "socket"
require "timeout"

# The optional client only receives synthetic fixture data over an inherited
# socket. Never put consent or callback values on a terminal or command line.
module McpPythonFixture
  def self.exercise!(origin, callback, member, other)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    parent, child = UNIXSocket.pair
    pid = Process.spawn({ "PATH" => ENV.fetch("PATH") }, "python3", "-I", "-B", File.join(__dir__, "mcp_client.py"),
      3 => child, unsetenv_others: true, in: File::NULL, out: File::NULL, err: File::NULL)
    child.close
    process = Process.detach(pid)
    Timeout.timeout(60) do
      parent.puts JSON.generate([ origin, callback, member.workspace_id, other.workspace_id ])
      url = JSON.parse(parent.gets(16_384))
      raise unless url.is_a?(String)

      result = yield(url)
      # In browser mode the client owns the loopback listener and receives
      # the redirect directly. Only the in-process form needs this reply.
      parent.puts JSON.generate(result) if callback
      raise unless parent.gets(16) == "ok\n" && process.value.success?
      raise unless DraftProposal.where(membership: member).count == 1
    end
    if callback
      puts "PASS Python SDK native OAuth, two default tools, workspace isolation and one suggestion"
    else
      puts "PASS Python SDK and Chromium, direct loopback callback, submission only, isolated suggestions"
    end
  ensure
    child&.close
    parent&.close
    if process && !process.join(1)
      Process.kill("KILL", pid)
      process.join
    end
  end

  def self.consent!(origin, url, member, password)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    settings = ENV.to_h.slice("PATH", "HOME", "TMPDIR", "PLAYWRIGHT_BROWSERS_PATH")
    input = JSON.generate([ origin, url, member.workspace_id, member.user.email_address, password ])
    output, _, status = Open3.capture3(settings, "node", File.join(__dir__, "mcp_browser.mjs"),
      stdin_data: input, unsetenv_others: true)
    raise unless status.success? && output == "ok\n"
  end
end
