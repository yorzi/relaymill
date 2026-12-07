class ScheduleContactBroadcasts < ActiveRecord::Migration[8.1]
  def change
    add_column :broadcast_approvals, :schedule_state, :string
    add_reference :broadcast_approvals, :scheduled_by, foreign_key: { to_table: :users }
    add_index :broadcast_approvals, %i[broadcast_id id], unique: true
    add_index :broadcast_approvals, :broadcast_id, unique: true, where: "schedule_state = 'sending'", name: "one_started_contact_broadcast"
    add_check_constraint :broadcast_approvals, "schedule_state IS NULL OR (schedule_state IN ('scheduled','sending') AND scheduled_by_id IS NOT NULL)"

    create_table :deliveries do |t|
      t.integer :workspace_id, null: false
      t.integer :broadcast_id, null: false
      t.integer :broadcast_approval_id, null: false
      t.integer :channel_account_id, null: false
      t.integer :contact_id, null: false
      t.integer :channel_identity_id, null: false
      t.integer :address_version, null: false
      t.string :channel_type, null: false
      t.string :status, null: false
      t.string :suppression_reason
      t.timestamps
      t.check_constraint "channel_type = 'email' AND address_version > 0"
      t.check_constraint "(status = 'claiming' AND suppression_reason IS NULL) OR (status = 'suppressed' AND suppression_reason IS NOT NULL)"
      t.index %i[broadcast_id contact_id channel_type], unique: true
      t.foreign_key :broadcasts, column: %i[workspace_id broadcast_id], primary_key: %i[workspace_id id]
      t.foreign_key :broadcast_approvals, column: %i[broadcast_id broadcast_approval_id], primary_key: %i[broadcast_id id]
      t.foreign_key :channel_accounts, column: %i[workspace_id channel_account_id], primary_key: %i[workspace_id id]
      # Frozen recipient IDs remain auditable after a contact or identity is removed.
    end
  end
end
