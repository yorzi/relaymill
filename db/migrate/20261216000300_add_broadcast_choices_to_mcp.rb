# frozen_string_literal: true

class AddBroadcastChoicesToMcp < ActiveRecord::Migration[8.1]
  TABLES = %i[oauth_access_grants oauth_access_tokens mcp_tokens].freeze

  def up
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
