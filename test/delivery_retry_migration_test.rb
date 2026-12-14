require_relative "../config/environment"
require "rails/test_help"
require_relative "../db/migrate/20261214000300_preserve_authorized_delivery_retries"
require_relative "../db/migrate/20261214000400_attribute_broadcast_unsubscribes"

class DeliveryRetryMigrationTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  class History < ActiveRecord::Base
    self.abstract_class = true
  end

  test "upgrade preserves existing attempt references and receipts and constrains every retry" do
    History.establish_connection(adapter: "sqlite3", database: ":memory:")
    History.connection_pool.with_connection do |connection|
      seed_history(connection)
      migration = PreserveAuthorizedDeliveryRetries.new
      migration.suppress_messages do
        %i[up down up].each do |direction|
          migration.exec_migration(connection, direction)
          verify_history(connection)
        end
      end
      assert_raises(ActiveRecord::RecordNotUnique) do
        connection.execute("INSERT INTO delivery_attempts (delivery_id, reference) VALUES (1, 'duplicate')")
      end
      assert_raises(ActiveRecord::InvalidForeignKey) do
        connection.execute("INSERT INTO delivery_attempts (delivery_id, reference, retry_of_id, authorized_by_id) VALUES (2, 'wrong', 1, 1)")
      end
      assert_raises(ActiveRecord::StatementInvalid) do
        connection.execute("INSERT INTO delivery_attempts (delivery_id, reference, retry_of_id) VALUES (1, 'missing', 1)")
      end
      connection.execute("INSERT INTO delivery_attempts (delivery_id, reference, retry_of_id, authorized_by_id) VALUES (1, 'next', 1, 1)")
      assert_raises(ActiveRecord::RecordNotUnique) do
        connection.execute("INSERT INTO delivery_attempts (delivery_id, reference, retry_of_id, authorized_by_id) VALUES (1, 'same', 1, 1)")
      end
      assert_raises(ActiveRecord::IrreversibleMigration) { migration.exec_migration(connection, :down) }
      assert_equal 2, connection.select_value("SELECT COUNT(*) FROM delivery_attempts")
      verify_history(connection)
    end
  ensure
    History.remove_connection
  end

  test "unsubscribe migration preserves a retry chain and will not discard a link or duplicate attribution" do
    History.establish_connection(adapter: "sqlite3", database: ":memory:")
    History.connection_pool.with_connection do |connection|
      seed_history(connection)
      retry_migration = PreserveAuthorizedDeliveryRetries.new
      retry_migration.suppress_messages { retry_migration.exec_migration(connection, :up) }
      connection.execute("INSERT INTO delivery_attempts (delivery_id, reference, retry_of_id, authorized_by_id) VALUES (1, 'next', 1, 1)")
      migration = AttributeBroadcastUnsubscribes.new
      migration.suppress_messages do
        %i[up down up].each do |direction|
          migration.exec_migration(connection, direction)
          verify_history(connection)
          assert_equal [ [ 1, 1 ] ], connection.select_rows("SELECT retry_of_id, authorized_by_id FROM delivery_attempts WHERE id = 2")
        end
      end
      connection.execute("UPDATE delivery_attempts SET unsubscribe_digest = 'first' WHERE id = 1")
      assert_raises(ActiveRecord::IrreversibleMigration) { migration.exec_migration(connection, :down) }
      assert_raises(ActiveRecord::RecordNotUnique) do
        connection.execute("UPDATE delivery_attempts SET unsubscribe_digest = 'first' WHERE id = 2")
      end
      connection.execute("UPDATE delivery_attempts SET unsubscribe_digest = 'second', unsubscribed_at = CURRENT_TIMESTAMP WHERE id = 2")
      assert_raises(ActiveRecord::RecordNotUnique) do
        connection.execute("UPDATE delivery_attempts SET unsubscribed_at = CURRENT_TIMESTAMP WHERE id = 1")
      end
      verify_history(connection)
    end
  ensure
    History.remove_connection
  end

  private

  def seed_history(connection)
    connection.create_table(:users)
    connection.create_table(:deliveries)
    connection.create_table(:delivery_attempts) do |t|
      t.references :delivery, null: false, foreign_key: true, index: { unique: true }
      t.string :reference, null: false
      t.index :reference, unique: true
    end
    connection.create_table(:delivery_receipts) do |t|
      t.references :delivery_attempt, null: false, foreign_key: true
    end
    connection.execute("INSERT INTO users (id) VALUES (1)")
    connection.execute("INSERT INTO deliveries (id) VALUES (1), (2)")
    connection.execute("INSERT INTO delivery_attempts (id, delivery_id, reference) VALUES (1, 1, 'original')")
    connection.execute("INSERT INTO delivery_receipts (delivery_attempt_id) VALUES (1)")
  end

  def verify_history(connection)
    assert_empty connection.select_rows("PRAGMA foreign_key_check")
    assert_equal [ [ 1, "original" ] ], connection.select_rows(<<~SQL)
      SELECT delivery_id, reference FROM delivery_attempts
      JOIN delivery_receipts ON delivery_receipts.delivery_attempt_id = delivery_attempts.id
    SQL
  end
end
