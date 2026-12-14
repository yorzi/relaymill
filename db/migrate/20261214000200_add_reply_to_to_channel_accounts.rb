class AddReplyToToChannelAccounts < ActiveRecord::Migration[8.1]
  def up
    add_column :channel_accounts, :reply_to, :string
  end

  def down
    if select_value("SELECT 1 FROM channel_accounts WHERE provider = 'smtp' LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve SMTP sender settings"
    end

    remove_column :channel_accounts, :reply_to
  end
end
