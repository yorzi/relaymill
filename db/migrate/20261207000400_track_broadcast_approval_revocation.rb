class TrackBroadcastApprovalRevocation < ActiveRecord::Migration[8.1]
  def change
    add_reference :broadcast_approvals, :revoked_by, foreign_key: { to_table: :users }
    add_column :broadcast_approvals, :revoked_at, :datetime
    remove_check_constraint :broadcast_approvals, "status IN ('pending','approved','rejected','superseded')"
    add_check_constraint :broadcast_approvals, "status IN ('pending','approved','rejected','superseded','revoked')"
  end
end
