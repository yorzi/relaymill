# frozen_string_literal: true

class AddBroadcastChoicesToMcp < ActiveRecord::Migration[8.1]
  TABLES = %i[oauth_access_grants oauth_access_tokens mcp_tokens].freeze
  CHOICES = %w[broadcast_submission broadcast_scheduling].freeze

  def up
    # Some preview databases used the previous version number for a
    # different migration. Keep their history and any existing decisions.
    existing = TABLES.flat_map do |table|
      connection.columns(table).select { |column| CHOICES.include?(column.name) }
    end
    if existing.any?
      complete = existing.size == TABLES.size * CHOICES.size &&
        existing.all? { |column| column.type == :boolean && !column.null && [ false, "0" ].include?(column.default) }
      raise ActiveRecord::MigrationError, "Check the existing broadcast choice columns before continuing" unless complete

      return
    end

    TABLES.each do |table|
      add_column table, :broadcast_submission, :boolean, null: false, default: false
      add_column table, :broadcast_scheduling, :boolean, null: false, default: false
    end
  end

  def down
    TABLES.each do |table|
      if select_value("SELECT 1 FROM #{table} WHERE broadcast_submission OR broadcast_scheduling LIMIT 1")
        raise ActiveRecord::IrreversibleMigration, "Preserve explicit broadcast consent history"
      end
    end

    TABLES.reverse_each do |table|
      remove_column table, :broadcast_scheduling
      remove_column table, :broadcast_submission
    end
  end
end
