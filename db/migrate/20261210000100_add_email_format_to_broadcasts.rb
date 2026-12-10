class AddEmailFormatToBroadcasts < ActiveRecord::Migration[8.1]
  def change
    add_column :broadcasts, :email_format, :string, default: "plain_text", null: false
  end
end
