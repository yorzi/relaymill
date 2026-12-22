# frozen_string_literal: true

require_relative "mcp_local_client"

# The optional client only receives synthetic fixture data over an inherited
# socket. Never put consent or callback values on a terminal or command line.
module McpPythonFixture
  def self.exercise!(origin, callback, member, other, password:)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    McpLocalClient.with_sdk(origin, callback, member.workspace_id, other.workspace_id) do |parent, url|
      result = yield(url)
      # In browser mode the client owns the loopback listener and receives
      # the redirect directly. Only the in-process form needs this reply.
      if callback
        parent.puts JSON.generate(result)
      else
        review_roles!(parent, origin, member, password)
      end
    end
    raise unless DraftProposal.where(membership: member).count == 1

    if callback
      puts "PASS Python SDK native OAuth, two default tools, workspace isolation and one suggestion"
    else
      puts "PASS cleared both optional operations on the way from Studio to Gallery"
      puts "PASS Python SDK and Chromium, direct loopback callback, submission only, isolated suggestions"
      puts "PASS same client across role changes, viewer counts only, submission restored, separate personal grant"
    end
  end

  def self.review_roles!(client, origin, member, password)
    raise unless client.gets(16) == "ready\n" && member.role == "editor"

    grant = McpToken.active.where(membership: member).sole
    raise unless grant.broadcast_allowed?(:submit) && !grant.broadcast_allowed?(:schedule)

    %w[viewer editor].each do |role|
      member.update!(role:)
      client.puts role
      raise unless client.gets(16) == "#{role}\n"
      current = McpToken.active.where(membership: member).sole
      raise unless current == grant && current.broadcast_allowed?(:submit) == (role == "editor")

      browser!(origin, member, password, role:)
    end
  end

  def self.browser!(origin, member, password, url: nil, role: nil)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    McpLocalClient.browser!(origin, member.workspace_id, member.user.email_address, password, url:, role:)
  end
end
