require_relative "../config/environment"
require "rails/test_help"
require_relative "../db/migrate/20261216000400_add_broadcast_choices_to_mcp"

class McpChoiceMigrationTest < ActiveSupport::TestCase
  VERSION = 20261216000400
  EARLIER = "20261216000300"

  setup do
    pool = ActiveRecord::Base.connection_pool
    @connection = pool.lease_connection
    @context = pool.migration_context
    @history = pool.schema_migration
    @history.create_version(EARLIER) unless @history.versions.include?(EARLIER)
  end

  test "an earlier version marker alone cannot suppress the six choices" do
    ActiveRecord::Migration.suppress_messages do
      @context.run(:down, VERSION)
      assert_includes @history.versions, EARLIER
      assert_not @connection.column_exists?(:mcp_tokens, :broadcast_submission)
      @context.up(VERSION)
    end
    assert_includes @history.versions, EARLIER
    assert_includes @history.versions, VERSION.to_s
    AddBroadcastChoicesToMcp::TABLES.each do |table|
      AddBroadcastChoicesToMcp::CHOICES.each do |name|
        column = @connection.columns(table).find { |candidate| candidate.name == name }
        assert_equal :boolean, column.type
        assert_not column.null
        assert_equal false, ActiveModel::Type::Boolean.new.cast(column.default)
      end
    end
  end

  test "a complete preview schema can advance without rewriting history" do
    @history.delete_version(VERSION.to_s)
    ActiveRecord::Migration.suppress_messages { @context.up(VERSION) }
    assert_includes @history.versions, EARLIER
    assert_includes @history.versions, VERSION.to_s
  end

  test "partial columns stop the migration before changing the remaining tables" do
    @connection.remove_column(:oauth_access_grants, :broadcast_scheduling)
    assert_raises(ActiveRecord::MigrationError) { AddBroadcastChoicesToMcp.new.up }
    assert_not @connection.column_exists?(:oauth_access_grants, :broadcast_scheduling)
    assert @connection.column_exists?(:mcp_tokens, :broadcast_scheduling)
  end

  test "a permissive default cannot be adopted as the preview schema" do
    @connection.change_column_default(:mcp_tokens, :broadcast_scheduling, true)
    assert_raises(ActiveRecord::MigrationError) { AddBroadcastChoicesToMcp.new.up }
  end
end
