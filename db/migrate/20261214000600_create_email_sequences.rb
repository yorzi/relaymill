class CreateEmailSequences < ActiveRecord::Migration[8.1]
  def up
    create_table :sequences do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :name, null: false
      t.datetime :period_start
      t.integer :period_hours
      t.integer :period_limit
      t.integer :next_hours
      t.integer :next_limit
      t.timestamps
      t.index %i[workspace_id id], unique: true
      t.check_constraint "period_start IS NULL OR (period_hours > 0 AND period_limit > 0 AND next_hours > 0 AND next_limit > 0)"
    end

    create_table :sequence_versions do |t|
      t.integer :workspace_id, null: false
      t.integer :sequence_id, null: false
      t.integer :revision, null: false
      t.integer :source_account_id, null: false
      t.string :source_topic, null: false
      t.integer :segment_id
      t.datetime :starts_at, null: false
      t.datetime :ends_at
      t.boolean :until_revoked, null: false
      t.integer :period_hours, null: false
      t.integer :period_limit, null: false
      t.boolean :expand_now, null: false, default: false
      t.json :intent, null: false
      t.string :intent_digest, null: false
      t.string :status, null: false, default: "pending"
      t.references :submitted_by, null: false, foreign_key: { to_table: :users }
      t.references :decided_by, foreign_key: { to_table: :users }
      t.datetime :decided_at
      t.references :revoked_by, foreign_key: { to_table: :users }
      t.datetime :revoked_at
      t.timestamps
      t.index %i[workspace_id sequence_id id], unique: true
      t.index %i[sequence_id revision], unique: true
      t.index :sequence_id, unique: true, where: "status IN ('pending','approved')", name: "one_current_sequence_version"
      t.index %i[workspace_id source_account_id source_topic status], name: "sequence_source"
      t.check_constraint "period_hours > 0 AND period_limit > 0 AND revision > 0"
      t.check_constraint "(until_revoked = 1 AND ends_at IS NULL) OR (until_revoked = 0 AND ends_at IS NOT NULL AND ends_at > starts_at)"
      t.check_constraint "status IN ('pending','approved','rejected','revoked','superseded')"
      t.check_constraint "status != 'approved' OR (decided_by_id IS NOT NULL AND decided_at IS NOT NULL)"
      t.foreign_key :sequences, column: %i[workspace_id sequence_id], primary_key: %i[workspace_id id]
      t.foreign_key :channel_accounts, column: %i[workspace_id source_account_id], primary_key: %i[workspace_id id]
      t.foreign_key :segments, column: %i[workspace_id segment_id], primary_key: %i[workspace_id id]
    end

    create_table :sequence_steps do |t|
      t.integer :workspace_id, null: false
      t.integer :sequence_id, null: false
      t.integer :sequence_version_id, null: false
      t.integer :channel_account_id, null: false
      t.integer :position, null: false
      t.integer :offset_minutes, null: false
      t.integer :expires_minutes
      t.string :topic, null: false
      t.string :subject, null: false
      t.text :body_markdown, null: false
      t.string :email_format, null: false
      t.index %i[sequence_version_id position], unique: true
      t.index %i[workspace_id sequence_version_id id], unique: true
      t.index %i[workspace_id sequence_version_id id channel_account_id], unique: true, name: "step_sender_key"
      t.check_constraint "position > 0 AND offset_minutes >= 0 AND (expires_minutes IS NULL OR expires_minutes > offset_minutes)"
      t.foreign_key :sequence_versions, column: %i[workspace_id sequence_id sequence_version_id], primary_key: %i[workspace_id sequence_id id]
      t.foreign_key :channel_accounts, column: %i[workspace_id channel_account_id], primary_key: %i[workspace_id id]
    end

    create_table :sequence_enrollments do |t|
      t.integer :workspace_id, null: false
      t.integer :sequence_id, null: false
      t.integer :sequence_version_id, null: false
      t.integer :source_delivery_id, null: false
      t.integer :source_attempt_id, null: false
      t.string :notification_id, null: false
      t.datetime :occurred_at
      t.integer :contact_id, null: false
      t.integer :channel_identity_id, null: false
      t.integer :address_version, null: false
      t.datetime :period_start
      t.integer :current_step_id
      t.datetime :due_at
      t.string :status, null: false
      t.string :reason
      t.references :changed_by, foreign_key: { to_table: :users }
      t.timestamps
      t.index %i[sequence_id source_delivery_id], unique: true, name: "one_sequence_trigger"
      t.index %i[sequence_id source_attempt_id notification_id], unique: true, name: "one_sequence_notification"
      t.index %i[sequence_id period_start], name: "sequence_usage"
      t.index %i[sequence_version_id period_start contact_id], unique: true, name: "one_member_per_window"
      t.index %i[sequence_id contact_id], unique: true, where: "status IN ('running','paused')", name: "one_open_enrollment"
      t.index %i[workspace_id sequence_version_id id contact_id channel_identity_id address_version], unique: true, name: "enrolled_identity_key"
      t.index %i[status due_at]
      t.check_constraint "status IN ('running','paused','stopped','completed','held','suppressed')"
      t.check_constraint "(status IN ('held','suppressed') AND period_start IS NULL AND current_step_id IS NULL AND due_at IS NULL) OR
        (status NOT IN ('held','suppressed') AND period_start IS NOT NULL AND current_step_id IS NOT NULL AND due_at IS NOT NULL AND occurred_at IS NOT NULL)"
      t.foreign_key :sequence_versions, column: %i[workspace_id sequence_id sequence_version_id], primary_key: %i[workspace_id sequence_id id]
      t.foreign_key :sequence_steps, column: %i[workspace_id sequence_version_id current_step_id], primary_key: %i[workspace_id sequence_version_id id]
      t.foreign_key :delivery_attempts, column: %i[source_delivery_id source_attempt_id], primary_key: %i[delivery_id id]
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Preserve approved versions and consumed quota" if select_value("SELECT 1 FROM sequences LIMIT 1")

    drop_table :sequence_enrollments
    drop_table :sequence_steps
    drop_table :sequence_versions
    drop_table :sequences
  end
end
