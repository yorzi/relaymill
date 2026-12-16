require_relative "../config/environment"
require "rails/test_help"
require "tmpdir"

class PreviewStoresTest < ActiveSupport::TestCase
  def with_stores
    Dir.mktmpdir do |directory|
      @directory = directory
      RelayMill::PreviewStores::TABLES.each do |role, tables|
        SQLite3::Database.open(path(role)) do |db|
          db.execute("CREATE TABLE schema_migrations (version text)")
          db.execute("INSERT INTO schema_migrations VALUES ('1')")
          tables.each { |name| db.execute("CREATE TABLE #{name} (id integer)") }
        end
      end
      yield
    end
  end

  test "a fresh schema or a live writer can be checked without changing the stores" do
    with_stores do
      verify
      SQLite3::Database.open(path(:primary)) do |db|
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("INSERT INTO workspaces VALUES (42)")
        db.transaction(:immediate) do
          verify
          assert_equal 42, db.get_first_value("SELECT id FROM workspaces")
        end
      end
    end
  end

  test "recovery requires the original claimed operator and an empty set of auxiliary stores" do
    with_stores do
      verify_recovery = -> { RelayMill::PreviewStores.verify_recovery!(@directory) }
      SQLite3::Database.open(path(:primary)) do |db|
        db.execute("ALTER TABLE instance_bootstraps ADD COLUMN operator_id INTEGER")
        db.execute("ALTER TABLE instance_bootstraps ADD COLUMN token_digest TEXT")
        db.execute("INSERT INTO users VALUES (5)")
        [ [], [ [ 1, nil, "unused" ] ], [ [ 1, 4, nil ] ], [ [ 1, 5, "unused" ] ], [ [ 1, 5, nil ], [ 2, nil, "unused" ] ] ].each do |rows|
          db.execute("DELETE FROM instance_bootstraps")
          rows.each { |row| db.execute("INSERT INTO instance_bootstraps VALUES (?,?,?)", row) }
          error = assert_raises(RelayMill::PreviewStores::Invalid, &verify_recovery)
          assert_equal "primary", error.message
        end
        db.execute("DELETE FROM instance_bootstraps")
        db.execute("INSERT INTO instance_bootstraps VALUES (1,5,NULL)")
      end
      verify_recovery.call
      SQLite3::Database.open(path(:queue)) { |db| db.execute("CREATE TABLE solid_queue_scheduled_executions (id integer)") }
      { queue: %w[solid_queue_jobs solid_queue_processes solid_queue_scheduled_executions],
        cache: %w[solid_cache_entries], cable: %w[solid_cable_messages] }.each do |role, tables|
        SQLite3::Database.open(path(role)) do |db|
          tables.each do |table|
            db.execute("INSERT INTO #{table} VALUES (1)")
            verify
            error = assert_raises(RelayMill::PreviewStores::Invalid, &verify_recovery)
            assert_equal role.to_s, error.message
            assert_equal 1, db.get_first_value("SELECT COUNT(*) FROM #{table}")
            db.execute("DELETE FROM #{table}")
          end
        end
      end
      verify_recovery.call
    end
  end

  test "each missing or empty file holds reinstall and is never initialized by the check" do
    with_stores do
      %i[primary queue cache cable].each do |role|
        original = path(role) + ".saved"
        File.rename(path(role), original)
        refused(role)
        assert_not File.exist?(path(role))
        File.write(path(role), "")
        refused(role)
        assert_equal 0, File.size(path(role))
        File.rename(original, path(role))
      end
      verify
    end
  end

  test "a swapped, unreadable or unversioned store fails with only its role" do
    with_stores do
      FileUtils.cp(path(:queue), path(:cable))
      refused(:cable)
      SQLite3::Database.open(path(:cache)) { |db| db.execute("DELETE FROM schema_migrations") }
      refused(:cache)
      File.write(path(:primary), "unreadable synthetic data")
      refused(:primary)
    end
  end

  private

  def path(role)
    File.join(@directory, "production_#{role}.sqlite3")
  end

  def verify
    RelayMill::PreviewStores.verify!(@directory)
  end

  def refused(role)
    error = assert_raises(RelayMill::PreviewStores::Invalid) { verify }
    assert_equal role.to_s, error.message
  end
end
