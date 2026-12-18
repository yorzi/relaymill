# frozen_string_literal: true

require "open3"

# Exercise an isolated copy of the SDK fixture, with no listener running.
# This is a test comparison, not a production credential import format.
module McpRestoreProbe
  def self.verify!(dir, member_id)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    raise unless config[:database] == File.join(dir, "test_primary.sqlite3")

    snapshot = File.join(dir, "review.sqlite3")
    source = File.join(dir, "stopped-source.sqlite3")
    live = McpToken.active.find_by!(membership_id: member_id)
    raise unless live.oauth_access_token&.accessible?
    personal = McpToken.active.where(oauth_access_token_id: nil).sole
    raise unless personal.read_allowed? && personal.write_allowed?
    identity = live.attributes.slice("id", "workspace_id", "membership_id", "user_id", "oauth_access_token_id", "token_digest")
    InstanceBootstrap.create!(id: 1, operator_id: live.user_id, expires_at: Time.current)
    capture(snapshot)
    live.revoke!
    raise unless live.reload.revoked_at && live.oauth_access_token.revoked?

    capture(source)
    compare(source, snapshot, local: 1, native: 1)

    # Keep the older copy isolated. The snapshot predates the decision and
    # cannot know about it until the operator reconciles later changes.
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    begin
      ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
      ActiveRecord::Base.establish_connection(config.merge(database: snapshot))
      raise unless ActiveRecord::Base.connection_db_config.database == snapshot

      stale = McpToken.find_by!(identity)
      raise unless stale.revoked_at.nil? && stale.oauth_access_token.accessible?
      raise if McpToken.active.exists?(id: stale.id)
      raise if McpOauth.issuer(Rack::Request.new(Rack::MockRequest.env_for(ENV.fetch("RELAYMILL_MCP_ORIGIN"))))

      suggestion = DraftProposal.find_by!(mcp_token_id: stale.id)
      begin
        suggestion.resolve!(stale.membership, confirm: true)
        raise "Review accepted an OAuth suggestion"
      rescue DraftProposal::Unavailable
        raise unless Broadcast.none? && Delivery.none?
      end

      # A personal token stays available for review. Revoking it on the
      # isolated copy must leave the source and its suggestion untouched.
      copied = McpToken.active.sole
      raise unless copied.id == personal.id && copied.read_allowed? && copied.write_allowed?
      copied.revoke!
      raise unless McpToken.active.none?
      pending = DraftProposal.find_by!(mcp_token_id: copied.id)
      begin
        pending.resolve!(copied.membership, confirm: true)
        raise "Review accepted a revoked personal suggestion"
      rescue DraftProposal::Unavailable
        raise unless pending.reload.confirmed_at.nil? && Broadcast.none? && Delivery.none?
      end

      separate = File.join(dir, "personal-only.sqlite3")
      capture(separate)
      compare(source, separate, local: 2, native: 1)

      # Model an explicit operator action on the matching synthetic record.
      stale.revoke!
      raise unless stale.reload.revoked_at && stale.oauth_access_token.revoked?
      applied = File.join(dir, "applied.sqlite3")
      capture(applied)
      compare(source, applied, local: 1, native: 0)
      ENV["RELAYMILL_RESTORE_REVIEW"] = previous
      raise unless McpToken.active.none?
      raise unless DraftProposal.count == 2 && Broadcast.none? && Delivery.none?
    ensure
      ENV["RELAYMILL_RESTORE_REVIEW"] = previous
      ActiveRecord::Base.establish_connection(config)
    end
    raise unless McpToken.find_by!(identity).revoked_at && DraftProposal.count == 2
    raise unless McpToken.active.sole == personal && !personal.reload.revoked_at
    raise unless DraftProposal.find_by!(mcp_token_id: personal.id).confirmed_at.nil?
    puts "PASS stopped comparisons found both decisions, then only the review copy's personal revocation"
    puts "PASS personal revocation held only on the review copy, original grant and suggestion intact"
    puts "PASS isolated OAuth review held the older grant and suggestion, then applied one later synthetic revocation explicitly"
  end

  # Called after the listener stops and the scheduler has revoked the app.
  # The app decision leaves an approved broadcast behind. Only its reviewer
  # changes that decision, on a separate synthetic instance.
  def self.verify_schedule!(dir)
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    raise unless Rails.env.test? && Broadcasts.dispatch_paused? && config[:database] == File.join(dir, "test_primary.sqlite3")

    sessions = Session.count
    request = BroadcastApproval.sole
    raise unless sessions.positive? && request.status == "approved" && request.schedule_state == "scheduled"
    InstanceBootstrap.create!(id: 1, operator_id: request.scheduled_by_id, expires_at: Time.current)
    original, raw, working, cleared, cancelled = %w[original raw working cleared cancelled].map do |name|
      File.join(dir, "#{name}.sqlite3")
    end
    capture(original)
    capture(raw)
    check_schedule(original, raw, sessions:, cancelled: false)

    capture(working)
    begin
      ActiveRecord::Base.establish_connection(config.merge(database: working))
      raise unless ActiveRecord::Base.connection_db_config.database == working

      Session.delete_all
      capture(cleared)
      check_schedule(original, cleared, sessions: 0, cancelled: false)
      copied = BroadcastApproval.sole
      raise unless copied.revoke!(copied.decided_by) == :ok && copied.reload.status == "revoked"

      capture(cancelled)
      check_schedule(cancelled, cleared, sessions: 0, cancelled: true)
    ensure
      ActiveRecord::Base.establish_connection(config)
    end
    raise unless Session.count == sessions && request.reload.status == "approved" && request.schedule_state == "scheduled"
    raise unless SolidQueue::Job.none? && Delivery.none? && DeliveryAttempt.none?

    puts "PASS held copied sessions, checked one waiting broadcast and detected an independent reviewer cancellation"
  end

  def self.check_schedule(source, review, sessions:, cancelled:)
    command = File.expand_path("../../bin/compare-mcp-access", __dir__)
    output, errors, status = Open3.capture3(RbConfig.ruby, command, "--restore-review", source, review)
    raise unless status.exitstatus == (sessions.positive? || cancelled ? 1 : 0) && errors.empty?
    raise unless output.include?("Keep dispatch paused") && output.lines.include?("review_sessions present=#{sessions}\n")
    raise unless output.lines.grep(/^[a-z_]+ source_only=0 review_only=0 changed=0$/).size == 5

    expected = "scheduled_broadcasts source_only=0 review_only=#{cancelled ? 1 : 0} changed=0"
    raise unless output.lines.include?("#{expected} source_total=#{cancelled ? 0 : 1} review_total=1\n")
  end

  def self.capture(path)
    ActiveRecord::Base.connection_pool.with_connection do |connection|
      connection.raw_connection.execute("VACUUM INTO ?", [ path ])
    end
  end

  def self.compare(source, review, local:, native:)
    command = File.expand_path("../../bin/compare-mcp-access", __dir__)
    output, errors, status = Open3.capture3(RbConfig.ruby, command, source, review)
    raise unless status.exitstatus == 1 && errors.empty? && output.include?("Keep dispatch paused")

    { memberships: 0, mcp_tokens: local, oauth_applications: 0,
      oauth_access_tokens: native, oauth_access_grants: 0 }.each do |table, count|
      raise unless output.lines.include?("#{table} source_only=0 review_only=0 changed=#{count}\n")
    end
  end
end
