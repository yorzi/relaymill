class CreateSegments < ActiveRecord::Migration[8.1]
  def change
    create_table :segments do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :name, null: false
      t.json :predicate, null: false
      t.timestamps
    end
  end
end
