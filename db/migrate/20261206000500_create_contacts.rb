class CreateContacts < ActiveRecord::Migration[8.1]
  def change
    create_table :contacts do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :name
      t.text :email
      t.string :email_domain
      t.string :external_id
      t.string :locale, null: false, default: "en"
      t.json :tags, null: false, default: []
      t.json :custom_attributes, null: false, default: {}
      t.timestamps
      t.index [ :workspace_id, :id ], unique: true
      t.index [ :workspace_id, :email_domain ]
      t.index [ :workspace_id, :external_id ], unique: true
    end

    create_table :channel_identities do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :contact, null: false
      t.string :channel_type, null: false
      t.text :address, null: false
      t.string :address_digest, null: false
      t.boolean :subscribed, null: false, default: false
      t.timestamps
      t.index [ :workspace_id, :channel_type, :address_digest ], unique: true
      t.foreign_key :contacts, column: [ :workspace_id, :contact_id ], primary_key: [ :workspace_id, :id ]
    end
  end
end
