# frozen_string_literal: true

require "sqlite3"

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
        end
      rescue SQLite3::Exception, SystemCallError
        raise Invalid, role.to_s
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
