class CreateSuppressions < ActiveRecord::Migration[8.1]
  def change
    create_table :suppressions do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :channel_type, null: false
      t.string :address_digest, null: false
      t.string :topic, null: false
      t.timestamps
      t.index %i[workspace_id channel_type address_digest topic], unique: true, name: "index_suppressions_on_target"
    end
  end
end
