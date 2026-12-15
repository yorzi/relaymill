class IndexBroadcastDeliveryStates < ActiveRecord::Migration[8.1]
  def change
    add_index :deliveries, %i[broadcast_id status], where: "broadcast_id IS NOT NULL"
  end
end
