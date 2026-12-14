class RecordContactDeletions < ActiveRecord::Migration[8.1]
  def up
    create_table :contact_deletions do |t|
      t.references :workspace, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :contact_id, null: false
      t.string :fingerprint, null: false
      t.datetime :deleted_at, null: false
      t.index [ :workspace_id, :contact_id ], unique: true
    end
  end

  def down
    if select_value("SELECT 1 FROM contact_deletions LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve contact deletion evidence"
    end

    drop_table :contact_deletions
  end
end
