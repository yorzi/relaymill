class CreateBroadcastApprovals < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :approver, :boolean, null: false, default: false
    create_table :broadcast_approvals do |t|
      t.references :broadcast, null: false, foreign_key: true
      t.references :submitted_by, null: false, foreign_key: { to_table: :users }
      t.references :decided_by, foreign_key: { to_table: :users }
      t.datetime :decided_at
      t.string :status, null: false, default: "pending"
      t.json :snapshot, null: false
      t.json :intent, null: false
      t.json :sender, null: false
      t.string :intent_digest, null: false
      t.timestamps
      t.check_constraint "status IN ('pending','approved','rejected','superseded')"
      t.index :broadcast_id, unique: true, where: "status IN ('pending','approved')", name: "one_current_broadcast_approval"
    end
  end
end
