class AddBroadcastReviewFields < ActiveRecord::Migration[8.1]
  def change
    add_index :segments, %i[workspace_id id], unique: true
    add_index :channel_accounts, %i[workspace_id id], unique: true
    change_table :broadcasts do |t|
      t.integer :segment_id
      t.integer :channel_account_id
      t.string :subject
      t.text :body_markdown
      t.datetime :scheduled_at
      t.foreign_key :segments, column: %i[workspace_id segment_id], primary_key: %i[workspace_id id]
      t.foreign_key :channel_accounts, column: %i[workspace_id channel_account_id], primary_key: %i[workspace_id id]
    end
  end
end
