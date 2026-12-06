class CreateMarketingPermissions < ActiveRecord::Migration[8.1]
  def change
    add_column :channel_identities, :address_version, :integer, null: false, default: 1
    add_column :channel_identities, :lock_version, :integer, null: false, default: 0

    create_table :marketing_permissions do |t|
      t.references :channel_identity, null: false, foreign_key: { on_delete: :cascade }
      t.integer :address_version, null: false
      t.string :topic, null: false
      t.text :source, null: false
      t.datetime :granted_at, null: false
      t.references :recorded_by, null: false, foreign_key: { to_table: :users }
      t.timestamps
      t.index %i[channel_identity_id address_version topic], unique: true, name: "index_permissions_on_target"
    end
  end
end
