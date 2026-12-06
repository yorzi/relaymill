class SelectWorkspaceModel < ActiveRecord::Migration[8.1]
  def up
    add_column :llm_settings, :active, :boolean, null: false, default: false
    add_index :llm_settings, :workspace_id, unique: true, where: "active = 1", name: "one_active_model_per_workspace"
    execute <<~SQL
      UPDATE llm_settings SET active = 1 WHERE workspace_id IN (
        SELECT workspace_id FROM llm_settings GROUP BY workspace_id HAVING COUNT(*) = 1
      )
    SQL
  end

  def down
    remove_index :llm_settings, name: "one_active_model_per_workspace"
    remove_column :llm_settings, :active
  end
end
