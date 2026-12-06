class CreateLlmSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :llm_settings do |t|
      t.references :workspace, null: false, foreign_key: true, index: false
      t.string :provider, null: false
      t.string :model, null: false
      t.text :api_key, null: false
      t.timestamps
      t.index [ :workspace_id, :provider ], unique: true
    end
  end
end
