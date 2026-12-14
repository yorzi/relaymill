class IdentifySequenceDeliveries < ActiveRecord::Migration[8.1]
  def up
    add_column :deliveries, :sequence_enrollment_id, :integer
    add_column :deliveries, :sequence_version_id, :integer
    add_column :deliveries, :sequence_step_id, :integer
    change_column_null :deliveries, :broadcast_id, true
    change_column_null :deliveries, :broadcast_approval_id, true
    add_check_constraint :deliveries, <<~SQL.squish, name: "delivery_authority"
      (broadcast_id IS NOT NULL AND broadcast_approval_id IS NOT NULL AND
       sequence_version_id IS NULL AND sequence_step_id IS NULL AND sequence_enrollment_id IS NULL)
      OR (broadcast_id IS NULL AND broadcast_approval_id IS NULL AND marketing = 1 AND
          sequence_version_id IS NOT NULL AND sequence_step_id IS NOT NULL AND sequence_enrollment_id IS NOT NULL)
    SQL
    add_index :deliveries, %i[sequence_enrollment_id sequence_step_id], unique: true, name: "one_delivery_per_member_step"
    add_foreign_key :deliveries, :sequence_steps,
      column: %i[workspace_id sequence_version_id sequence_step_id channel_account_id],
      primary_key: %i[workspace_id sequence_version_id id channel_account_id]
    add_foreign_key :deliveries, :sequence_enrollments,
      column: %i[workspace_id sequence_version_id sequence_enrollment_id contact_id channel_identity_id address_version],
      primary_key: %i[workspace_id sequence_version_id id contact_id channel_identity_id address_version]
  end

  def down
    if select_value("SELECT 1 FROM deliveries WHERE sequence_step_id IS NOT NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve attempted steps and their original approvals"
    end

    remove_foreign_key :deliveries, :sequence_enrollments
    remove_foreign_key :deliveries, :sequence_steps
    remove_index :deliveries, name: "one_delivery_per_member_step"
    remove_check_constraint :deliveries, name: "delivery_authority"
    change_column_null :deliveries, :broadcast_id, false
    change_column_null :deliveries, :broadcast_approval_id, false
    remove_columns :deliveries, :sequence_step_id, :sequence_enrollment_id, :sequence_version_id
  end
end
