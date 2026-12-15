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
