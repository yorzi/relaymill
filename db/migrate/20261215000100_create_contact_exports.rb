class CreateContactExports < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_exports do |t|
      t.references :workspace, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :security_version, null: false
      t.string :reference, null: false
      t.string :status, null: false, default: "preparing"
      t.integer :last_contact_id, null: false
      t.integer :total, null: false
      t.integer :processed, null: false, default: 0
      t.json :parts, null: false, default: []
      t.timestamps
      t.index :reference, unique: true
      t.index :created_at
      t.index %i[workspace_id user_id created_at]
      t.check_constraint "processed >= 0 AND processed <= total"
      t.check_constraint "status IN ('preparing', 'ready', 'changed', 'revoked')"
    end
  end
end
