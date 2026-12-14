class PreserveAuthorizedDeliveryRetries < ActiveRecord::Migration[8.1]
  def up
    add_column :delivery_attempts, :rejection_code, :string
    add_column :delivery_attempts, :retry_of_id, :integer
    add_column :delivery_attempts, :authorized_by_id, :integer
    add_foreign_key :delivery_attempts, :users, column: :authorized_by_id
    add_check_constraint :delivery_attempts, "(retry_of_id IS NULL) = (authorized_by_id IS NULL)", name: "retry_authorization"
    add_index :delivery_attempts, [ :delivery_id, :id ], unique: true
    add_foreign_key :delivery_attempts, :delivery_attempts, column: [ :delivery_id, :retry_of_id ], primary_key: [ :delivery_id, :id ]
    add_index :delivery_attempts, :retry_of_id, unique: true
    remove_index :delivery_attempts, name: "index_delivery_attempts_on_delivery_id"
    add_index :delivery_attempts, :delivery_id, unique: true, where: "retry_of_id IS NULL", name: "one_initial_attempt"
  end

  def down
    if select_value("SELECT 1 FROM delivery_attempts WHERE retry_of_id IS NOT NULL OR rejection_code IS NOT NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Preserve rejection evidence and retry authorizations"
    end

    remove_index :delivery_attempts, name: "one_initial_attempt"
    add_index :delivery_attempts, :delivery_id, unique: true
    remove_foreign_key :delivery_attempts, :delivery_attempts
    remove_index :delivery_attempts, [ :delivery_id, :id ]
    remove_index :delivery_attempts, :retry_of_id
    remove_check_constraint :delivery_attempts, name: "retry_authorization"
    remove_foreign_key :delivery_attempts, :users
    remove_columns :delivery_attempts, :authorized_by_id, :retry_of_id, :rejection_code
  end
end
