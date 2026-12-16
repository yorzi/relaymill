class LinkMcpTokensToOauth < ActiveRecord::Migration[8.1]
  def up
    add_reference :mcp_tokens, :oauth_access_token, index: { unique: true }, foreign_key: { on_delete: :cascade }
  end

  def down
    if select_value("SELECT 1 FROM mcp_tokens WHERE oauth_access_token_id IS NOT NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve OAuth token history and draft references"
    end
    remove_reference :mcp_tokens, :oauth_access_token, foreign_key: true
  end
end
