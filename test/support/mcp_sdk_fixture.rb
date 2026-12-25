# frozen_string_literal: true

require_relative "mcp_local_client"

# The optional client only receives synthetic fixture data over an inherited
# socket. Never put consent or callback values on a terminal or command line.
module McpSdkFixture
  def self.exercise!(origin, callback, member, other, password:, operation:, sdk:, reconnect: false)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?
    raise unless callback ? operation.nil? : %i[submit schedule].include?(operation)

    raise if reconnect && (sdk != :python || callback || operation != :submit)
    name = { python: "Python", node: "Node" }.fetch(sdk)
    mode = reconnect ? :reconnect : operation
    McpLocalClient.with_sdk(origin, callback, member.workspace_id, other.workspace_id, operation: mode, sdk:) do |parent, url|
      url = decline_then_restart!(parent, origin, member, password, url) if reconnect
      result = yield(url)
      # In browser mode the client owns the loopback listener and receives
      # the redirect directly. Only the in-process form needs this reply.
      if callback
        parent.puts JSON.generate(result)
      else
        parent.puts "suggest" if sdk == :node
        review_roles!(parent, origin, member, password, operation, sdk)
      end
    end
    raise unless DraftProposal.where(membership: member).count == 1

    puts "PASS Node SDK reconnected with the same grant and suggestion" if sdk == :node
    if callback
      puts "PASS #{name} SDK native OAuth, two default tools, workspace isolation and one suggestion"
    else
      choice = operation == :schedule ? "scheduling" : "submission"
      puts "PASS cleared both optional operations on the way from Studio to Gallery"
      puts "PASS #{name} SDK and Chromium, direct loopback callback, #{choice} only, isolated suggestions"
      puts "PASS same client across role changes, viewer counts only, #{choice} restored, separate personal grant"
    end
  end

  def self.decline_then_restart!(client, origin, member, password, url)
    browser!(origin, member, password, url:, operation: :deny_schedule)
    raise unless client.gets(16) == "denied\n" && Doorkeeper::Application.count == 1 &&
      Doorkeeper::AccessGrant.none? && Doorkeeper::AccessToken.none? && McpToken.where(membership: member).none?

    client.puts "reconnect"
    fresh = JSON.parse(client.gets(16_384))
    old, current = [ url, fresh ].map { |value| URI.decode_www_form(URI(value).query).to_h }
    raise unless %w[client_id redirect_uri].all? { |field| current.fetch(field) == old.fetch(field) }
    raise unless %w[state code_challenge].all? { |field| current.fetch(field) != old.fetch(field) }

    fresh
  end

  def self.check_access!(grant, operation, role)
    editor = role == "editor"
    raise unless grant.membership.role == role && grant.read_allowed? && grant.write_allowed? == editor
    raise unless grant.broadcast_allowed?(:submit) == (editor && operation == :submit) &&
      grant.broadcast_allowed?(:schedule) == (editor && operation == :schedule)
  end

  def self.review_roles!(client, origin, member, password, operation, sdk)
    raise unless client.gets(16) == "ready\n" && member.role == "editor"

    grant = McpToken.active.where(membership: member).sole
    check_access!(grant, operation, "editor")

    %w[viewer editor].each do |role|
      member.update!(role:)
      client.puts role
      raise unless client.gets(16) == "#{role}\n"
      current = McpToken.active.where(membership: member).sole
      raise unless current == grant
      check_access!(current, operation, role)

      browser!(origin, member, password, role:, operation:, sdk:)
    end
  end

  def self.browser!(origin, member, password, operation:, sdk: :python, url: nil, role: nil)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?

    operation = "node_#{operation}" if sdk == :node
    McpLocalClient.browser!(origin, member.workspace_id, member.user.email_address, password, url:, role:, operation:)
  end
end
