class CreateBroadcastDrafts < ActiveRecord::Migration[8.1]
  def change
    create_table :broadcasts do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :name, null: false
      t.string :topic, null: false
      t.string :channel_type, null: false
      t.timestamps
      t.index %i[workspace_id id], unique: true
    end

    create_table :broadcast_recipients do |t|
      t.integer :workspace_id, null: false
      t.integer :broadcast_id, null: false
      t.integer :contact_id, null: false
      t.integer :channel_identity_id, null: false
      t.integer :address_version, null: false
      t.timestamps
      t.index %i[broadcast_id contact_id], unique: true
      t.foreign_key :broadcasts, column: %i[workspace_id broadcast_id], primary_key: %i[workspace_id id], on_delete: :cascade
      # Preserve the selection if the identity or contact is subsequently removed.
    end
  end
end
