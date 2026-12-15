class AllowVerifiedOrderSources < ActiveRecord::Migration[8.1]
  def up
    add_column :sequence_versions, :connector_source, :string
    change_column_null :sequence_versions, :source_account_id, true
    add_check_constraint :sequence_versions, <<~SQL.squish, name: "sequence_source_kind"
      (source_account_id IS NOT NULL AND connector_source IS NULL) OR
      (source_account_id IS NULL AND connector_source IS NOT NULL AND source_topic = 'order_paid')
    SQL
    add_index :sequence_versions, %i[workspace_id connector_source status], name: "sequence_connector"
    change_column_null :sequence_enrollments, :source_delivery_id, true
    change_column_null :sequence_enrollments, :source_attempt_id, true
    add_check_constraint :sequence_enrollments, <<~SQL.squish, name: "sequence_source_pair"
      (source_delivery_id IS NULL AND source_attempt_id IS NULL) OR
      (source_delivery_id IS NOT NULL AND source_attempt_id IS NOT NULL)
    SQL
    add_index :sequence_enrollments, %i[sequence_id notification_id], unique: true,
      where: "source_delivery_id IS NULL", name: "one_connector_enrollment"
  end

  def down
    if select_value("SELECT 1 FROM sequence_versions WHERE connector_source IS NOT NULL LIMIT 1") ||
        select_value("SELECT 1 FROM sequence_enrollments WHERE source_delivery_id IS NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve order approvals and enrollment history"
    end
    remove_index :sequence_enrollments, name: "one_connector_enrollment"
    remove_check_constraint :sequence_enrollments, name: "sequence_source_pair"
    change_column_null :sequence_enrollments, :source_attempt_id, false
    change_column_null :sequence_enrollments, :source_delivery_id, false
    remove_index :sequence_versions, name: "sequence_connector"
    remove_check_constraint :sequence_versions, name: "sequence_source_kind"
    change_column_null :sequence_versions, :source_account_id, false
    remove_column :sequence_versions, :connector_source
  end
end
