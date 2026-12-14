class AddConsentBoundEmailEngagement < ActiveRecord::Migration[8.1]
  def up
    create_table :tracking_consents do |t|
      t.references :marketing_permission, null: false, foreign_key: { on_delete: :cascade }
      t.references :recorded_by, null: false, foreign_key: { to_table: :users }
      t.references :revoked_by, foreign_key: { to_table: :users }
      t.string :reference, null: false, index: { unique: true }
      t.text :source, null: false
      t.datetime :granted_at, null: false
      t.datetime :retain_until, null: false
      t.datetime :revoked_at
      t.timestamps
      t.index :marketing_permission_id, unique: true, where: "revoked_at IS NULL", name: "one_current_tracking_consent"
      t.check_constraint "(revoked_at IS NULL) = (revoked_by_id IS NULL) AND retain_until > granted_at"
    end

    create_table :broadcast_links do |t|
      t.references :broadcast, null: false, foreign_key: { on_delete: :cascade }
      t.string :fingerprint, null: false
      t.text :destination, null: false
      t.index [ :broadcast_id, :fingerprint ], unique: true
    end

    create_table :engagement_events do |t|
      t.references :delivery_attempt, null: false, foreign_key: { on_delete: :cascade }
      t.references :tracking_consent, null: false, foreign_key: { on_delete: :cascade }
      t.references :broadcast_link, foreign_key: true
      t.string :type, null: false
      t.boolean :automated, null: false
      t.datetime :occurred_at, null: false
      t.index [ :delivery_attempt_id, :type, :occurred_at ], name: "engagement_window"
      t.check_constraint "(type = 'OpenEvent' AND broadcast_link_id IS NULL) OR (type = 'ClickEvent' AND (broadcast_link_id IS NOT NULL OR automated = 1))"
    end
  end

  def down
    %w[engagement_events broadcast_links tracking_consents].each do |table|
      raise ActiveRecord::IrreversibleMigration, "Preserve issued links and consent records" if select_value("SELECT 1 FROM #{table} LIMIT 1")
    end
    drop_table :engagement_events
    drop_table :broadcast_links
    drop_table :tracking_consents
  end
end
