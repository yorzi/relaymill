class CreateContactTopicOptOuts < ActiveRecord::Migration[8.1]
  def up
    create_table :contact_topic_opt_outs do |t|
      t.integer :workspace_id, null: false
      t.integer :contact_id, null: false
      t.string :channel_type, null: false
      t.string :topic, null: false
      t.timestamps
      t.index %i[workspace_id contact_id channel_type topic], unique: true, name: "index_contact_opt_outs_on_scope"
      t.foreign_key :contacts, column: %i[workspace_id contact_id], primary_key: %i[workspace_id id], on_delete: :cascade
    end

    execute <<~SQL
      INSERT INTO contact_topic_opt_outs (workspace_id, contact_id, channel_type, topic, created_at, updated_at)
      SELECT s.workspace_id, i.contact_id, s.channel_type, s.topic, MIN(s.created_at), MIN(s.created_at)
      FROM suppressions s JOIN channel_identities i
        ON i.workspace_id = s.workspace_id AND i.channel_type = s.channel_type AND i.address_digest = s.address_digest
      GROUP BY s.workspace_id, i.contact_id, s.channel_type, s.topic
    SQL
  end

  def down
    drop_table :contact_topic_opt_outs
  end
end
