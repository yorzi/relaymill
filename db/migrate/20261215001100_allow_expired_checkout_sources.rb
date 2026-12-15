class AllowExpiredCheckoutSources < ActiveRecord::Migration[8.1]
  def up
    replace_constraint("source_topic IN ('order_paid', 'checkout_expired')")
  end

  def down
    if select_value("SELECT 1 FROM sequence_versions WHERE connector_source IS NOT NULL AND source_topic = 'checkout_expired' LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve checkout expiry approvals and enrollment history"
    end
    replace_constraint("source_topic = 'order_paid'")
  end

  private

  def replace_constraint(topic)
    remove_check_constraint :sequence_versions, name: "sequence_source_kind"
    add_check_constraint :sequence_versions, <<~SQL.squish, name: "sequence_source_kind"
      (source_account_id IS NOT NULL AND connector_source IS NULL) OR
      (source_account_id IS NULL AND connector_source IS NOT NULL AND #{topic})
    SQL
  end
end
