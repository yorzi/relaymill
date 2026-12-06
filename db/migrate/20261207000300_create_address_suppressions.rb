class CreateAddressSuppressions < ActiveRecord::Migration[8.1]
  def change
    create_table :address_suppressions do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :channel_type, null: false
      t.string :address_digest, null: false
      t.string :reason, null: false
      t.timestamps
      t.index %i[workspace_id channel_type address_digest], unique: true, name: "index_address_suppressions_on_target"
      t.check_constraint "reason IN ('manual','hard_bounce','complaint')"
    end
  end
end
