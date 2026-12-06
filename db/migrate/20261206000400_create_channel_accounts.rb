class CreateChannelAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :channel_accounts do |t|
      t.references :workspace, null: false, foreign_key: true, index: false
      t.string :provider, null: false
      t.string :region, null: false
      t.string :from_address, null: false
      t.text :credentials, null: false
      t.timestamps
      t.index [ :workspace_id, :provider ], unique: true
    end
  end
end
