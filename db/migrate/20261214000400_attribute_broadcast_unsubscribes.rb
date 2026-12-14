class AttributeBroadcastUnsubscribes < ActiveRecord::Migration[8.1]
  def up
    add_column :delivery_attempts, :unsubscribe_digest, :string
    add_column :delivery_attempts, :unsubscribed_at, :datetime
    add_index :delivery_attempts, :unsubscribe_digest, unique: true, where: "unsubscribe_digest IS NOT NULL"
    add_index :delivery_attempts, :delivery_id, unique: true, where: "unsubscribed_at IS NOT NULL", name: "one_unsubscribe_per_delivery"
  end

  def down
    if select_value("SELECT 1 FROM delivery_attempts WHERE unsubscribe_digest IS NOT NULL OR unsubscribed_at IS NOT NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve issued unsubscribe links and withdrawal history"
    end

    remove_index :delivery_attempts, name: "one_unsubscribe_per_delivery"
    remove_index :delivery_attempts, :unsubscribe_digest
    remove_columns :delivery_attempts, :unsubscribe_digest, :unsubscribed_at
  end
end
