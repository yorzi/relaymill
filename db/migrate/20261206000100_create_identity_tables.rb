class CreateIdentityTables < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email_address, null: false
      t.string :password_digest, null: false
      t.string :locale, null: false, default: "en"
      t.timestamps
      t.index :email_address, unique: true
    end

    create_table :workspaces do |t|
      t.string :name, null: false
      t.timestamps
    end

    create_table :memberships do |t|
      t.references :user, null: false, foreign_key: true
      t.references :workspace, null: false, foreign_key: true
      t.string :role, null: false
      t.index [ :user_id, :workspace_id ], unique: true
      t.check_constraint "role IN ('admin','editor','viewer')"
      t.timestamps
    end

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end

    create_table :instance_bootstraps do |t|
      t.string :token_digest
      t.datetime :expires_at, null: false
      t.references :operator, foreign_key: { to_table: :users }
      t.check_constraint "id = 1"
      t.check_constraint "(operator_id IS NULL) != (token_digest IS NULL)"
    end
  end
end
