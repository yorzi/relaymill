class BindBroadcastRenderInputs < ActiveRecord::Migration[8.1]
  def change
    add_column :broadcast_approvals, :recipient_input_digests, :json, default: {}, null: false
  end
end
