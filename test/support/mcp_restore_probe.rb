# frozen_string_literal: true

# Exercise an isolated copy of the SDK fixture, with no listener running.
# This is a test comparison, not a production credential import format.
module McpRestoreProbe
  def self.verify!(dir, member_id)
    raise unless Rails.env.test? && Broadcasts.dispatch_paused?
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    raise unless config[:database] == File.join(dir, "test_primary.sqlite3")

    snapshot = File.join(dir, "review.sqlite3")
    live = McpToken.active.find_by!(membership_id: member_id)
    raise unless live.oauth_access_token&.accessible?
    personal = McpToken.active.where(oauth_access_token_id: nil).sole
    raise unless personal.read_allowed? && personal.write_allowed?
    identity = live.attributes.slice("id", "workspace_id", "membership_id", "user_id", "oauth_access_token_id", "token_digest")
    ActiveRecord::Base.connection_pool.with_connection do |connection|
      connection.raw_connection.execute("VACUUM INTO ?", [ snapshot ])
    end
    live.revoke!
    raise unless live.reload.revoked_at && live.oauth_access_token.revoked?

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

      # Model an explicit operator action on the matching synthetic record.
      stale.revoke!
      raise unless stale.reload.revoked_at && stale.oauth_access_token.revoked?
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
    puts "PASS personal revocation held only on the review copy, original grant and suggestion intact"
    puts "PASS isolated OAuth review held the older grant and suggestion, then applied one later synthetic revocation explicitly"
  end
end
