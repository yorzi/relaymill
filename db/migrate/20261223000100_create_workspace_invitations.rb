# frozen_string_literal: true

class CreateWorkspaceInvitations < ActiveRecord::Migration[8.1]
  def up
    add_index :memberships, %i[workspace_id id], unique: true

    create_table :workspace_invitations do |t|
      t.references :workspace, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :issuer_membership, null: false, index: false
      t.foreign_key :memberships, column: %i[workspace_id issuer_membership_id],
        primary_key: %i[workspace_id id], on_delete: :cascade
      t.text :email_address, null: false
      t.string :role, null: false
      t.string :token_digest, null: false, index: { unique: true }
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :revoked_at
      t.timestamps
      t.index %i[workspace_id issuer_membership_id]
      t.index %i[workspace_id expires_at], where: "used_at IS NULL AND revoked_at IS NULL"
      t.check_constraint "role IN ('viewer', 'editor')"
      t.check_constraint "used_at IS NULL OR revoked_at IS NULL"
    end
  end

  def down
    if select_value("SELECT 1 FROM workspace_invitations LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve workspace invitations and their usage history"
    end
    drop_table :workspace_invitations
    remove_index :memberships, %i[workspace_id id]
  end
end
