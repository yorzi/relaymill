# frozen_string_literal: true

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

      parent.puts JSON.generate(yield(url))
      raise unless parent.gets(16) == "ok\n" && process.value.success?
      raise unless DraftProposal.where(membership: member).count == 1
    end
    puts "PASS Python SDK native OAuth, two default tools, workspace isolation and one suggestion"
  ensure
    child&.close
    parent&.close
    if process && !process.join(1)
      Process.kill("KILL", pid)
      process.join
    end
  end
end
