class CreateManualEmailOptOuts < ActiveRecord::Migration[8.1]
  def up
    create_table :manual_email_opt_outs do |t|
      t.references :contact_topic_opt_out, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.references :recorded_by, null: false, foreign_key: { to_table: :users }
      t.string :source, null: false
      t.check_constraint "source IN ('email', 'phone', 'in_person', 'support')"
      t.timestamps
    end
  end

  def down
    if select_value("SELECT 1 FROM manual_email_opt_outs LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve manual email opt-out evidence"
    end
    drop_table :manual_email_opt_outs
  end
end
