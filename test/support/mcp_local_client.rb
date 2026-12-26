# frozen_string_literal: true

require "json"
require "open3"
require "socket"
require "timeout"

# The host and packaged checks use private pipes. Keep callbacks, sessions
# and synthetic passwords out of process arguments.
module McpLocalClient
  def self.with_sdk(origin, callback, selected, other, ca: nil, sdk: :python, operation: (callback ? nil : :submit))
    command = case sdk
    when :python
      [ "python3", "-I", "-B", File.join(__dir__, "mcp_client.py") ]
    when :node
      raise if ca && (callback || operation == :reconnect)
      raise unless callback ? operation.nil? : %i[submit schedule reconnect].include?(operation)

      [ "node", File.expand_path("../../tools/verify-mcp/client.mjs", __dir__) ]
    else
      raise ArgumentError
    end
    parent, child = UNIXSocket.pair
    pid = Process.spawn({ "PATH" => ENV.fetch("PATH") }, *command,
      3 => child, unsetenv_others: true, in: File::NULL, out: File::NULL, err: File::NULL)
    child.close
    process = Process.detach(pid)
    Timeout.timeout(90) do
      settings = [ origin, callback, selected, other, operation ]
      settings << ca if ca
      parent.puts JSON.generate(settings)
      url = JSON.parse(parent.gets(16_384))
      raise unless url.is_a?(String)

      yield parent, url
      raise unless parent.gets(16) == "ok\n" && process.value.success?
    end
  ensure
    child&.close
    parent&.close
    if process && !process.join(1)
      Process.kill("KILL", pid)
      process.join
    end
  end

  def self.browser!(origin, workspace, email, password, url: nil, role: nil, pin: nil, operation: :submit)
    settings = ENV.to_h.slice("PATH", "HOME", "TMPDIR", "PLAYWRIGHT_BROWSERS_PATH")
    input = [ origin, url, workspace, email, password, role, operation ]
    input << pin if pin
    output, _, status = Open3.capture3(settings, "node", File.join(__dir__, "mcp_browser.mjs"),
      stdin_data: JSON.generate(input), unsetenv_others: true)
    raise unless status.success? && output == "ok\n"
  end
end
