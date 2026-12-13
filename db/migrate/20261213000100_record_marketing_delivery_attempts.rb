class RecordMarketingDeliveryAttempts < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :deliveries, "(status = 'claiming' AND suppression_reason IS NULL) OR (status = 'suppressed' AND suppression_reason IS NOT NULL)"
    add_column :deliveries, :marketing, :boolean, null: false, default: false
    add_check_constraint :deliveries, <<~SQL.squish, name: "delivery_status"
      (status = 'suppressed' AND suppression_reason IS NOT NULL) OR
      (suppression_reason IS NULL AND (status = 'claiming' OR
        (marketing = 1 AND status IN ('unknown','failed','provider_accepted','delivered','bounced','complained'))))
    SQL
    add_index :deliveries, [ :marketing, :status, :id ]

    create_table :delivery_attempts do |t|
      t.references :delivery, null: false, foreign_key: true, index: { unique: true }
      t.string :reference, null: false
      t.string :address_digest, null: false
      t.string :topic_arn, null: false
      t.string :provider_message_id
      t.string :outcome, null: false
      t.datetime :started_at, null: false
      t.datetime :responded_at
      t.index :reference, unique: true
      t.index [ :topic_arn, :provider_message_id ], unique: true
    end

    create_table :delivery_receipts do |t|
      t.references :delivery_attempt, null: false, foreign_key: true
      t.string :notification_id, null: false
      t.string :event, null: false
      t.datetime :received_at, null: false
      t.index [ :delivery_attempt_id, :notification_id ], unique: true
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Preserve marketing attempts and suppression evidence" if select_value("SELECT 1 FROM deliveries WHERE marketing = 1 LIMIT 1")

    drop_table :delivery_receipts
    drop_table :delivery_attempts
    remove_index :deliveries, [ :marketing, :status, :id ]
    remove_check_constraint :deliveries, name: "delivery_status"
    remove_column :deliveries, :marketing
    add_check_constraint :deliveries, "(status = 'claiming' AND suppression_reason IS NULL) OR (status = 'suppressed' AND suppression_reason IS NOT NULL)"
  end
end
