# frozen_string_literal: true

require "sqlite3"
require "tmpdir"

module RelayMill
  # Run before Rails opens a connection. db:prepare may otherwise create a
  # missing store and make a previously configured preview look brand new.
  class PreviewStores
    class Invalid < StandardError; end

    TABLES = {
      primary: %w[instance_bootstraps users workspaces contacts],
      queue: %w[solid_queue_jobs solid_queue_processes],
      cache: %w[solid_cache_entries],
      cable: %w[solid_cable_messages]
    }.freeze

    def self.verify!(directory)
      TABLES.each do |role, tables|
        path = File.join(directory, "production_#{role}.sqlite3")
        raise Invalid, role.to_s if File.symlink?(path) || !File.file?(path) || !File.size?(path)

        SQLite3::Database.open(path, readonly: true) do |db|
          db.busy_timeout(2_000)
          raise Invalid, role.to_s unless db.get_first_value("SELECT version FROM schema_migrations LIMIT 1")
          tables.each { |table| db.get_first_value("SELECT 1 FROM #{table} LIMIT 1") }
          yield role, db if block_given?
        end
      rescue SQLite3::Exception, SystemCallError
        raise Invalid, role.to_s
      end
    end

    # Publish only into an empty, dedicated volume. SQLite includes committed
    # WAL rows in the snapshot. Never carry a signed-in session into a review.
    def self.retain_review!(directory, volume)
      raise Invalid, "destination" if File.symlink?(volume) || !File.directory?(volume) || !Dir.empty?(volume)

      verify_recovery!(directory)
      Dir.mktmpdir(".review-", volume) do |parent|
        staged = File.join(parent, "review")
        Dir.mkdir(staged, 0o700)
        verify!(directory) do |role, db|
          copy = File.join(staged, "production_#{role}.sqlite3")
          db.execute("VACUUM INTO ?", [ copy ])
          File.chmod(0o600, copy)
          next unless role == :primary

          SQLite3::Database.open(copy) do |target|
            target.execute("DELETE FROM sessions")
            # Codes issued before the snapshot may since have been used or revoked.
            if target.get_first_value("SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'workspace_invitations'")
              target.execute(<<~SQL)
                UPDATE workspace_invitations SET revoked_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP
                WHERE used_at IS NULL AND revoked_at IS NULL
              SQL
            end
          end
        end
        verify_recovery!(staged)
        raise Invalid, "destination" unless Dir.children(volume) == [ File.basename(parent) ]

        File.rename(staged, File.join(volume, "review"))
      end
    rescue SystemCallError
      raise Invalid, "destination"
    end

    # Only for a stopped, disposable restore. A normal reinstall may have
    # queued jobs and an unclaimed bootstrap and must leave both intact.
    def self.verify_recovery!(directory)
      verify!(directory) do |role, db|
        raise Invalid, role.to_s unless db.execute("PRAGMA quick_check") == [ [ "ok" ] ] && !db.get_first_row("PRAGMA foreign_key_check")

        if role == :primary
          operator = db.get_first_value(<<~SQL)
            SELECT 1 FROM instance_bootstraps b JOIN users u ON u.id = b.operator_id
            WHERE b.id = 1 AND b.token_digest IS NULL AND (SELECT COUNT(*) FROM instance_bootstraps) = 1
          SQL
          raise Invalid, "primary" unless operator
        else
          db.execute("SELECT name FROM sqlite_schema WHERE type = 'table' AND name GLOB 'solid_*'").each do |(table)|
            raise Invalid, role.to_s unless table.match?(/\Asolid_[a-z_]+\z/)
            raise Invalid, role.to_s if db.get_first_value("SELECT 1 FROM #{table} LIMIT 1")
          end
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    RelayMill::PreviewStores.verify!("/rails/storage")
    puts "Checked the four existing preview stores."
  rescue RelayMill::PreviewStores::Invalid => error
    abort "Cannot verify the #{error.message} preview store. Check the original data and backup before retrying."
  end
end
