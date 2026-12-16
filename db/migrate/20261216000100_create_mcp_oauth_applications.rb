class CreateMcpOauthApplications < ActiveRecord::Migration[8.1]
  def up
    create_table :oauth_applications do |t|
      t.string :name, null: false
      t.string :uid, null: false, index: { unique: true }
      t.string :secret
      t.text :redirect_uri, null: false
      t.string :scopes, null: false
      t.boolean :confidential, null: false
      t.string :issuer, null: false
      t.timestamps
    end

    # Doorkeeper deletes both associations when retiring a registration.
    # Match workspace credentials' membership lifetime even for a rejoin.
    %i[oauth_access_grants oauth_access_tokens].each do |table|
      create_table table do |t|
        t.references :application, null: false, foreign_key: { to_table: :oauth_applications }
        t.references :resource_owner, null: false, foreign_key: { to_table: :users }
        t.references :workspace, null: false, foreign_key: true
        t.references :membership, null: false
        t.foreign_key :memberships, column: %i[workspace_id resource_owner_id membership_id],
          primary_key: %i[workspace_id user_id id], on_delete: :cascade
        t.string :resource, null: false
        t.string :token, null: false, index: { unique: true }
        t.integer :expires_in, null: false
        t.string :scopes, null: false
        t.datetime :created_at, null: false
        t.datetime :revoked_at
        if table == :oauth_access_grants
          t.text :redirect_uri, null: false
          t.string :code_challenge, null: false
          t.string :code_challenge_method, null: false
        else
          t.string :refresh_token
        end
      end
    end
  end

  def down
    if select_value("SELECT 1 FROM oauth_applications LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve registered MCP clients and grant history"
    end
    drop_table :oauth_access_tokens
    drop_table :oauth_access_grants
    drop_table :oauth_applications
  end
end
