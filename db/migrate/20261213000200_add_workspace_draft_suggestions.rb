class AddWorkspaceDraftSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_index :memberships, [ :workspace_id, :user_id, :id ], unique: true
    create_table :mcp_tokens do |t|
      t.references :workspace, null: false
      t.references :user, null: false
      t.references :membership, null: false
      t.foreign_key :memberships, column: [ :workspace_id, :user_id, :membership_id ],
        primary_key: [ :workspace_id, :user_id, :id ], on_delete: :cascade
      t.string :token_digest, null: false, index: { unique: true }
      t.boolean :writable, null: false, default: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.timestamps
    end

    create_table :draft_proposals do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :membership, foreign_key: { on_delete: :nullify }
      t.references :mcp_token, foreign_key: { on_delete: :nullify }
      t.references :broadcast, foreign_key: true, index: { unique: true }
      t.string :source, null: false
      t.string :request_id
      t.string :topic, null: false
      t.text :subject, null: false
      t.text :body_markdown, null: false
      t.datetime :confirmed_at
      t.datetime :discarded_at
      t.timestamps
      t.index [ :mcp_token_id, :request_id ], unique: true
    end
  end
end
