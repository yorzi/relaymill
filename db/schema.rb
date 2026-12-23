# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_23_000200) do
  create_table "address_suppressions", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "channel_type", null: false
    t.string "address_digest", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "channel_type", "address_digest"], name: "index_address_suppressions_on_target", unique: true
    t.index ["workspace_id"], name: "index_address_suppressions_on_workspace_id"
    t.check_constraint "reason IN ('manual','hard_bounce','complaint')"
  end

  create_table "broadcast_approvals", force: :cascade do |t|
    t.integer "broadcast_id", null: false
    t.integer "submitted_by_id", null: false
    t.integer "decided_by_id"
    t.datetime "decided_at"
    t.string "status", default: "pending", null: false
    t.json "snapshot", null: false
    t.json "intent", null: false
    t.json "sender", null: false
    t.string "intent_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "revoked_by_id"
    t.datetime "revoked_at"
    t.string "schedule_state"
    t.integer "scheduled_by_id"
    t.json "recipient_input_digests", default: {}, null: false
    t.index ["broadcast_id", "id"], name: "index_broadcast_approvals_on_broadcast_id_and_id", unique: true
    t.index ["broadcast_id"], name: "index_broadcast_approvals_on_broadcast_id"
    t.index ["broadcast_id"], name: "one_current_broadcast_approval", unique: true, where: "status IN ('pending','approved')"
    t.index ["broadcast_id"], name: "one_started_contact_broadcast", unique: true, where: "schedule_state = 'sending'"
    t.index ["decided_by_id"], name: "index_broadcast_approvals_on_decided_by_id"
    t.index ["revoked_by_id"], name: "index_broadcast_approvals_on_revoked_by_id"
    t.index ["scheduled_by_id"], name: "index_broadcast_approvals_on_scheduled_by_id"
    t.index ["submitted_by_id"], name: "index_broadcast_approvals_on_submitted_by_id"
    t.check_constraint "schedule_state IS NULL OR (schedule_state IN ('scheduled','sending') AND scheduled_by_id IS NOT NULL)"
    t.check_constraint "status IN ('pending','approved','rejected','superseded','revoked')"
  end

  create_table "broadcast_links", force: :cascade do |t|
    t.integer "broadcast_id", null: false
    t.string "fingerprint", null: false
    t.text "destination", null: false
    t.index ["broadcast_id", "fingerprint"], name: "index_broadcast_links_on_broadcast_id_and_fingerprint", unique: true
    t.index ["broadcast_id"], name: "index_broadcast_links_on_broadcast_id"
  end

  create_table "broadcast_recipients", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "broadcast_id", null: false
    t.integer "contact_id", null: false
    t.integer "channel_identity_id", null: false
    t.integer "address_version", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["broadcast_id", "contact_id"], name: "index_broadcast_recipients_on_broadcast_id_and_contact_id", unique: true
  end

  create_table "broadcasts", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "name", null: false
    t.string "topic", null: false
    t.string "channel_type", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "segment_id"
    t.integer "channel_account_id"
    t.string "subject"
    t.text "body_markdown"
    t.datetime "scheduled_at"
    t.string "email_format", default: "plain_text", null: false
    t.index ["workspace_id", "id"], name: "index_broadcasts_on_workspace_id_and_id", unique: true
    t.index ["workspace_id"], name: "index_broadcasts_on_workspace_id"
  end

  create_table "channel_accounts", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "provider", null: false
    t.string "region", null: false
    t.string "from_address", null: false
    t.text "credentials", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "reply_to"
    t.index ["workspace_id", "id"], name: "index_channel_accounts_on_workspace_id_and_id", unique: true
    t.index ["workspace_id", "provider"], name: "index_channel_accounts_on_workspace_id_and_provider", unique: true
  end

  create_table "channel_identities", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "contact_id", null: false
    t.string "channel_type", null: false
    t.text "address", null: false
    t.string "address_digest", null: false
    t.boolean "subscribed", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "address_version", default: 1, null: false
    t.integer "lock_version", default: 0, null: false
    t.index ["contact_id"], name: "index_channel_identities_on_contact_id"
    t.index ["workspace_id", "channel_type", "address_digest"], name: "idx_on_workspace_id_channel_type_address_digest_ecd82050ea", unique: true
    t.index ["workspace_id"], name: "index_channel_identities_on_workspace_id"
  end

  create_table "contact_deletions", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "contact_id", null: false
    t.string "fingerprint", null: false
    t.datetime "deleted_at", null: false
    t.index ["workspace_id", "contact_id"], name: "index_contact_deletions_on_workspace_id_and_contact_id", unique: true
  end

  create_table "contact_exports", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "user_id", null: false
    t.string "security_version", null: false
    t.string "reference", null: false
    t.string "status", default: "preparing", null: false
    t.integer "last_contact_id", null: false
    t.integer "total", null: false
    t.integer "processed", default: 0, null: false
    t.json "parts", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_contact_exports_on_created_at"
    t.index ["reference"], name: "index_contact_exports_on_reference", unique: true
    t.index ["user_id"], name: "index_contact_exports_on_user_id"
    t.index ["workspace_id", "user_id", "created_at"], name: "idx_on_workspace_id_user_id_created_at_5206746328"
    t.index ["workspace_id"], name: "index_contact_exports_on_workspace_id"
    t.check_constraint "processed >= 0 AND processed <= total"
    t.check_constraint "status IN ('preparing', 'ready', 'changed', 'revoked')"
  end

  create_table "contact_topic_opt_outs", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "contact_id", null: false
    t.string "channel_type", null: false
    t.string "topic", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "contact_id", "channel_type", "topic"], name: "index_contact_opt_outs_on_scope", unique: true
  end

  create_table "contacts", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "name"
    t.text "email"
    t.string "email_domain"
    t.string "external_id"
    t.string "locale", default: "en", null: false
    t.json "tags", default: [], null: false
    t.json "custom_attributes", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "email_domain"], name: "index_contacts_on_workspace_id_and_email_domain"
    t.index ["workspace_id", "external_id"], name: "index_contacts_on_workspace_id_and_external_id", unique: true
    t.index ["workspace_id", "id"], name: "index_contacts_on_workspace_id_and_id", unique: true
    t.index ["workspace_id"], name: "index_contacts_on_workspace_id"
  end

  create_table "deliveries", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "broadcast_id"
    t.integer "broadcast_approval_id"
    t.integer "channel_account_id", null: false
    t.integer "contact_id", null: false
    t.integer "channel_identity_id", null: false
    t.integer "address_version", null: false
    t.string "channel_type", null: false
    t.string "status", null: false
    t.string "suppression_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "marketing", default: false, null: false
    t.integer "sequence_enrollment_id"
    t.integer "sequence_version_id"
    t.integer "sequence_step_id"
    t.index ["broadcast_id", "contact_id", "channel_type"], name: "idx_on_broadcast_id_contact_id_channel_type_36446246b4", unique: true
    t.index ["broadcast_id", "status"], name: "index_deliveries_on_broadcast_id_and_status", where: "broadcast_id IS NOT NULL"
    t.index ["marketing", "status", "id"], name: "index_deliveries_on_marketing_and_status_and_id"
    t.index ["sequence_enrollment_id", "sequence_step_id"], name: "one_delivery_per_member_step", unique: true
    t.check_constraint "(broadcast_id IS NOT NULL AND broadcast_approval_id IS NOT NULL AND sequence_version_id IS NULL AND sequence_step_id IS NULL AND sequence_enrollment_id IS NULL) OR (broadcast_id IS NULL AND broadcast_approval_id IS NULL AND marketing = 1 AND sequence_version_id IS NOT NULL AND sequence_step_id IS NOT NULL AND sequence_enrollment_id IS NOT NULL)", name: "delivery_authority"
    t.check_constraint "(status = 'suppressed' AND suppression_reason IS NOT NULL) OR (suppression_reason IS NULL AND (status = 'claiming' OR (marketing = 1 AND status IN ('unknown','failed','provider_accepted','delivered','bounced','complained'))))", name: "delivery_status"
    t.check_constraint "channel_type = 'email' AND address_version > 0"
  end

  create_table "delivery_attempts", force: :cascade do |t|
    t.integer "delivery_id", null: false
    t.string "reference", null: false
    t.string "address_digest", null: false
    t.string "topic_arn", null: false
    t.string "provider_message_id"
    t.string "outcome", null: false
    t.datetime "started_at", null: false
    t.datetime "responded_at"
    t.string "rejection_code"
    t.integer "retry_of_id"
    t.integer "authorized_by_id"
    t.string "unsubscribe_digest"
    t.datetime "unsubscribed_at"
    t.index ["delivery_id", "id"], name: "index_delivery_attempts_on_delivery_id_and_id", unique: true
    t.index ["delivery_id"], name: "one_initial_attempt", unique: true, where: "retry_of_id IS NULL"
    t.index ["delivery_id"], name: "one_unsubscribe_per_delivery", unique: true, where: "unsubscribed_at IS NOT NULL"
    t.index ["reference"], name: "index_delivery_attempts_on_reference", unique: true
    t.index ["retry_of_id"], name: "index_delivery_attempts_on_retry_of_id", unique: true
    t.index ["topic_arn", "provider_message_id"], name: "index_delivery_attempts_on_topic_arn_and_provider_message_id", unique: true
    t.index ["unsubscribe_digest"], name: "index_delivery_attempts_on_unsubscribe_digest", unique: true, where: "unsubscribe_digest IS NOT NULL"
    t.check_constraint "(retry_of_id IS NULL) = (authorized_by_id IS NULL)", name: "retry_authorization"
  end

  create_table "delivery_receipts", force: :cascade do |t|
    t.integer "delivery_attempt_id", null: false
    t.string "notification_id", null: false
    t.string "event", null: false
    t.datetime "received_at", null: false
    t.index ["delivery_attempt_id", "notification_id"], name: "idx_on_delivery_attempt_id_notification_id_acaec8b6c5", unique: true
    t.index ["delivery_attempt_id"], name: "index_delivery_receipts_on_delivery_attempt_id"
  end

  create_table "draft_proposals", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "user_id", null: false
    t.integer "membership_id"
    t.integer "mcp_token_id"
    t.integer "broadcast_id"
    t.string "source", null: false
    t.string "request_id"
    t.string "topic", null: false
    t.text "subject", null: false
    t.text "body_markdown", null: false
    t.datetime "confirmed_at"
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["broadcast_id"], name: "index_draft_proposals_on_broadcast_id", unique: true
    t.index ["mcp_token_id", "request_id"], name: "index_draft_proposals_on_mcp_token_id_and_request_id", unique: true
    t.index ["mcp_token_id"], name: "index_draft_proposals_on_mcp_token_id"
    t.index ["membership_id"], name: "index_draft_proposals_on_membership_id"
    t.index ["user_id"], name: "index_draft_proposals_on_user_id"
    t.index ["workspace_id"], name: "index_draft_proposals_on_workspace_id"
  end

  create_table "engagement_events", force: :cascade do |t|
    t.integer "delivery_attempt_id", null: false
    t.integer "tracking_consent_id", null: false
    t.integer "broadcast_link_id"
    t.string "type", null: false
    t.boolean "automated", null: false
    t.datetime "occurred_at", null: false
    t.index ["broadcast_link_id"], name: "index_engagement_events_on_broadcast_link_id"
    t.index ["delivery_attempt_id", "type", "occurred_at"], name: "engagement_window"
    t.index ["delivery_attempt_id"], name: "index_engagement_events_on_delivery_attempt_id"
    t.index ["tracking_consent_id"], name: "index_engagement_events_on_tracking_consent_id"
    t.check_constraint "(type = 'OpenEvent' AND broadcast_link_id IS NULL) OR (type = 'ClickEvent' AND (broadcast_link_id IS NOT NULL OR automated = 1))"
  end

  create_table "instance_bootstraps", force: :cascade do |t|
    t.string "token_digest"
    t.datetime "expires_at", null: false
    t.integer "operator_id"
    t.index ["operator_id"], name: "index_instance_bootstraps_on_operator_id"
    t.check_constraint "(operator_id IS NULL) != (token_digest IS NULL)"
    t.check_constraint "id = 1"
  end

  create_table "llm_settings", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "provider", null: false
    t.string "model", null: false
    t.text "api_key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "active", default: false, null: false
    t.index ["workspace_id", "provider"], name: "index_llm_settings_on_workspace_id_and_provider", unique: true
    t.index ["workspace_id"], name: "one_active_model_per_workspace", unique: true, where: "active = 1"
  end

  create_table "manual_email_opt_outs", force: :cascade do |t|
    t.integer "contact_topic_opt_out_id", null: false
    t.integer "recorded_by_id", null: false
    t.string "source", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_topic_opt_out_id"], name: "index_manual_email_opt_outs_on_contact_topic_opt_out_id", unique: true
    t.index ["recorded_by_id"], name: "index_manual_email_opt_outs_on_recorded_by_id"
    t.check_constraint "source IN ('email', 'phone', 'in_person', 'support')"
  end

  create_table "marketing_permissions", force: :cascade do |t|
    t.integer "channel_identity_id", null: false
    t.integer "address_version", null: false
    t.string "topic", null: false
    t.text "source", null: false
    t.datetime "granted_at", null: false
    t.integer "recorded_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_identity_id", "address_version", "topic"], name: "index_permissions_on_target", unique: true
    t.index ["channel_identity_id"], name: "index_marketing_permissions_on_channel_identity_id"
    t.index ["recorded_by_id"], name: "index_marketing_permissions_on_recorded_by_id"
  end

  create_table "mcp_tokens", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "user_id", null: false
    t.integer "membership_id", null: false
    t.string "token_digest", null: false
    t.boolean "writable", default: false, null: false
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "oauth_access_token_id"
    t.boolean "broadcast_submission", default: false, null: false
    t.boolean "broadcast_scheduling", default: false, null: false
    t.index ["membership_id"], name: "index_mcp_tokens_on_membership_id"
    t.index ["oauth_access_token_id"], name: "index_mcp_tokens_on_oauth_access_token_id", unique: true
    t.index ["token_digest"], name: "index_mcp_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_mcp_tokens_on_user_id"
    t.index ["workspace_id"], name: "index_mcp_tokens_on_workspace_id"
  end

  create_table "memberships", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "workspace_id", null: false
    t.string "role", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "approver", default: false, null: false
    t.index ["user_id", "workspace_id"], name: "index_memberships_on_user_id_and_workspace_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
    t.index ["workspace_id", "id"], name: "index_memberships_on_workspace_id_and_id", unique: true
    t.index ["workspace_id", "user_id", "id"], name: "index_memberships_on_workspace_id_and_user_id_and_id", unique: true
    t.index ["workspace_id"], name: "index_memberships_on_workspace_id"
    t.check_constraint "role IN ('admin','editor','viewer')"
  end

  create_table "oauth_access_grants", force: :cascade do |t|
    t.integer "application_id", null: false
    t.integer "resource_owner_id", null: false
    t.integer "workspace_id", null: false
    t.integer "membership_id", null: false
    t.string "resource", null: false
    t.string "token", null: false
    t.integer "expires_in", null: false
    t.string "scopes", null: false
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.text "redirect_uri", null: false
    t.string "code_challenge", null: false
    t.string "code_challenge_method", null: false
    t.boolean "broadcast_submission", default: false, null: false
    t.boolean "broadcast_scheduling", default: false, null: false
    t.index ["application_id"], name: "index_oauth_access_grants_on_application_id"
    t.index ["membership_id"], name: "index_oauth_access_grants_on_membership_id"
    t.index ["resource_owner_id"], name: "index_oauth_access_grants_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_grants_on_token", unique: true
    t.index ["workspace_id"], name: "index_oauth_access_grants_on_workspace_id"
  end

  create_table "oauth_access_tokens", force: :cascade do |t|
    t.integer "application_id", null: false
    t.integer "resource_owner_id", null: false
    t.integer "workspace_id", null: false
    t.integer "membership_id", null: false
    t.string "resource", null: false
    t.string "token", null: false
    t.integer "expires_in", null: false
    t.string "scopes", null: false
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.string "refresh_token"
    t.boolean "broadcast_submission", default: false, null: false
    t.boolean "broadcast_scheduling", default: false, null: false
    t.index ["application_id"], name: "index_oauth_access_tokens_on_application_id"
    t.index ["membership_id"], name: "index_oauth_access_tokens_on_membership_id"
    t.index ["resource_owner_id"], name: "index_oauth_access_tokens_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_tokens_on_token", unique: true
    t.index ["workspace_id"], name: "index_oauth_access_tokens_on_workspace_id"
  end

  create_table "oauth_applications", force: :cascade do |t|
    t.string "name", null: false
    t.string "uid", null: false
    t.string "secret"
    t.text "redirect_uri", null: false
    t.string "scopes", null: false
    t.boolean "confidential", null: false
    t.string "issuer", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["uid"], name: "index_oauth_applications_on_uid", unique: true
  end

  create_table "rails_ai_admin_audit_events", force: :cascade do |t|
    t.string "actor_ref", limit: 150, null: false
    t.string "tenant_ref", limit: 150, null: false
    t.string "resource_key", null: false
    t.string "operation", null: false
    t.string "status", null: false
    t.string "code", null: false
    t.string "record_id", limit: 150
    t.string "correlation_ref", limit: 36, null: false
    t.string "origin", null: false
    t.json "changed_fields", default: [], null: false
    t.datetime "created_at", null: false
    t.string "proposed_by_actor_ref", limit: 150
    t.index ["correlation_ref"], name: "raa_audit_correlation"
    t.index ["tenant_ref", "created_at"], name: "raa_audit_tenant"
    t.index ["tenant_ref", "resource_key", "id"], name: "raa_audit_tenant_resource_id"
    t.index ["tenant_ref", "resource_key", "record_id", "id"], name: "raa_audit_record"
  end

  create_table "rails_ai_admin_batch_items", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "parent_run_id", limit: 36, null: false
    t.string "operation_run_id", limit: 36, null: false
    t.bigint "selection_item_id", null: false
    t.string "target_id", limit: 150, null: false
    t.bigint "expected_version", null: false
    t.integer "position", null: false
    t.string "status", default: "queued", null: false
    t.string "lease_owner", limit: 36
    t.integer "generation", default: 0, null: false
    t.integer "attempts", default: 0, null: false
    t.string "last_code", limit: 64
    t.datetime "lease_expires_at"
    t.datetime "next_attempt_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["operation_run_id"], name: "raa_batch_child", unique: true
    t.index ["parent_run_id", "position"], name: "raa_batch_order", unique: true
    t.index ["parent_run_id", "target_id"], name: "raa_batch_target", unique: true
    t.index ["selection_item_id"], name: "raa_batch_selection_item"
    t.index ["status", "lease_expires_at", "next_attempt_at"], name: "raa_batch_due"
    t.index ["status", "next_attempt_at"], name: "raa_batch_queued"
    t.check_constraint "position BETWEEN 0 AND 9999 AND expected_version >= 0 AND generation >= 0 AND attempts >= 0", name: "raa_batch_bounds"
    t.check_constraint "status IN ('queued', 'running', 'succeeded', 'failed', 'cancelled')", name: "raa_batch_status"
  end

  create_table "rails_ai_admin_import_drafts", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "tenant_ref", limit: 150, null: false
    t.string "actor_ref", limit: 150, null: false
    t.string "resource_key", limit: 150, null: false
    t.string "security_version", limit: 150, null: false
    t.string "resource_signature", limit: 64, null: false
    t.string "filename", limit: 160, null: false
    t.integer "row_count", null: false
    t.text "payload_blob"
    t.json "mapping", null: false
    t.json "excluded", null: false
    t.string "match_field", limit: 100
    t.string "duplicates", default: "skip", null: false
    t.string "status", default: "draft", null: false
    t.string "confirmed_digest", limit: 64
    t.integer "created_count"
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "execution_zone", limit: 64
    t.index ["expires_at"], name: "index_rails_ai_admin_import_drafts_on_expires_at"
    t.index ["tenant_ref", "actor_ref", "resource_key", "created_at"], name: "raa_import_drafts_owner"
    t.check_constraint "status IN ('draft', 'admitted')", name: "raa_import_draft_status"
  end

  create_table "rails_ai_admin_import_rows", force: :cascade do |t|
    t.string "draft_id", limit: 36, null: false
    t.integer "number", null: false
    t.text "input_blob"
    t.string "status", default: "queued", null: false
    t.string "error_code", limit: 64
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["draft_id", "number"], name: "raa_import_row_number", unique: true
    t.index ["status", "draft_id"], name: "raa_import_row_pending"
    t.check_constraint "status IN ('queued','created','skipped','failed')", name: "raa_import_row_status"
  end

  create_table "rails_ai_admin_operation_runs", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "actor_ref", limit: 150, null: false
    t.string "tenant_ref", limit: 150, null: false
    t.string "security_version", limit: 150, null: false
    t.string "resource_key", null: false
    t.string "operation", null: false
    t.string "operation_version", null: false
    t.string "target_id", limit: 150
    t.string "record_id", limit: 150
    t.bigint "expected_version"
    t.string "input_digest", limit: 64
    t.string "approved_digest", limit: 64
    t.string "status", default: "proposed", null: false
    t.string "origin", default: "ui", null: false
    t.string "approved_by_ref", limit: 150
    t.datetime "confirmed_at"
    t.datetime "expires_at"
    t.datetime "completed_at"
    t.bigint "audit_event_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "warning_code"
    t.string "selection_id", limit: 36
    t.string "parent_run_id", limit: 36
    t.string "selection_digest", limit: 64
    t.string "manifest_resource_version", limit: 64
    t.json "input_payload"
    t.json "manifest_payload"
    t.datetime "execution_deadline"
    t.datetime "cancellation_requested_at"
    t.string "proposed_by_actor_ref", limit: 150
    t.string "approval_mode", limit: 32, default: "self", null: false
    t.string "approver_security_version", limit: 150
    t.string "approval_note", limit: 500
    t.string "verification_status", limit: 32
    t.json "verification_report"
    t.string "compensates_run_id", limit: 36
    t.bigint "post_version"
    t.json "undo_payload"
    t.string "retry_of_run_id", limit: 36
    t.index ["audit_event_id"], name: "raa_runs_audit_event"
    t.index ["compensates_run_id"], name: "raa_runs_compensates"
    t.index ["parent_run_id", "target_id"], name: "raa_child_target", unique: true
    t.index ["retry_of_run_id"], name: "raa_runs_retry_of"
    t.index ["selection_id"], name: "raa_runs_selection"
    t.index ["status", "expires_at"], name: "raa_runs_expiry"
    t.index ["tenant_ref", "actor_ref", "created_at"], name: "raa_runs_owner"
    t.index ["tenant_ref", "approval_mode", "status", "expires_at"], name: "raa_runs_pending_approvals"
    t.check_constraint "approval_mode IN ('self', 'separate_actor', 'any_reviewer')", name: "raa_runs_approval_mode"
    t.check_constraint "status IN ('proposed', 'queued', 'running', 'succeeded', 'failed', 'partially_succeeded', 'cancelled', 'reconciliation_required')", name: "raa_runs_status"
    t.check_constraint "verification_status IS NULL OR verification_status IN ('passed', 'warning', 'failed', 'error')", name: "raa_runs_verification_status"
  end

  create_table "rails_ai_admin_recipe_runs", force: :cascade do |t|
    t.string "recipe_id", limit: 36, null: false
    t.integer "recipe_version", null: false
    t.string "tenant_ref", limit: 150, null: false
    t.string "principal_ref", limit: 150, null: false
    t.string "trigger_kind", null: false
    t.string "status", null: false
    t.string "dedup_key", limit: 128, null: false
    t.string "target_id", limit: 150
    t.string "budget_slot", limit: 150
    t.string "task_id", limit: 36
    t.json "definition", null: false
    t.string "error_code", limit: 64
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["budget_slot"], name: "raa_recipe_provider_slot", unique: true, where: "budget_slot IS NOT NULL"
    t.index ["recipe_id", "created_at"], name: "raa_recipe_history"
    t.index ["recipe_id", "dedup_key"], name: "raa_recipe_occurrence", unique: true
    t.index ["status", "created_at"], name: "raa_recipe_pending"
  end

  create_table "rails_ai_admin_recipes", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "tenant_ref", limit: 150, null: false
    t.string "owner_ref", limit: 150, null: false
    t.string "owner_epoch", limit: 150, null: false
    t.string "principal_ref", limit: 150, null: false
    t.string "principal_epoch", limit: 150, null: false
    t.string "slug", limit: 64, null: false
    t.string "resource_key", limit: 64, null: false
    t.string "name", limit: 80, null: false
    t.integer "version", default: 1, null: false
    t.text "instructions", null: false
    t.json "plan", null: false
    t.string "trigger_kind", default: "manual", null: false
    t.string "schedule_cron", limit: 64
    t.string "time_zone", limit: 64
    t.string "event_name", limit: 100
    t.string "overlap_policy", default: "skip", null: false
    t.integer "max_runs_per_day", default: 24, null: false
    t.boolean "enabled", default: false, null: false
    t.datetime "next_run_at"
    t.datetime "paused_at"
    t.string "pause_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enabled", "next_run_at"], name: "raa_recipe_schedule"
    t.index ["tenant_ref", "event_name", "enabled"], name: "raa_recipe_events"
    t.index ["tenant_ref", "slug"], name: "raa_recipe_slug", unique: true
    t.check_constraint "trigger_kind IN ('manual','schedule','event') AND overlap_policy IN ('skip','queue_one') AND max_runs_per_day BETWEEN 1 AND 100", name: "raa_recipe_bounds"
  end

  create_table "rails_ai_admin_saved_queries", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "tenant_ref", limit: 150, null: false
    t.string "actor_ref", limit: 150, null: false
    t.string "resource_key", limit: 150, null: false
    t.string "name", limit: 80, null: false
    t.json "query_ast", null: false
    t.integer "ast_version", default: 1, null: false
    t.boolean "shared", default: false, null: false
    t.boolean "pinned", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tenant_ref", "actor_ref", "resource_key"], name: "raa_reports_owner"
    t.index ["tenant_ref", "shared", "pinned"], name: "raa_reports_overview"
  end

  create_table "rails_ai_admin_saved_views", force: :cascade do |t|
    t.string "actor_ref", limit: 150, null: false
    t.string "tenant_ref", limit: 150, null: false
    t.string "resource_key", limit: 100, null: false
    t.string "name", limit: 80, null: false
    t.text "state", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tenant_ref", "actor_ref", "resource_key", "name"], name: "raa_saved_views_owner_name", unique: true
  end

  create_table "rails_ai_admin_selection_items", force: :cascade do |t|
    t.string "selection_id", limit: 36, null: false
    t.string "target_id", limit: 150, null: false
    t.bigint "expected_version", null: false
    t.integer "position", null: false
    t.index ["selection_id", "position"], name: "raa_selection_order", unique: true
    t.index ["selection_id", "target_id"], name: "raa_selection_targets", unique: true
    t.check_constraint "expected_version >= 0 AND position BETWEEN 0 AND 9999", name: "raa_selection_item_bounds"
  end

  create_table "rails_ai_admin_selections", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "actor_ref", limit: 150, null: false
    t.string "tenant_ref", limit: 150, null: false
    t.string "security_version", limit: 150, null: false
    t.string "resource_key", null: false
    t.string "resource_version", limit: 64, null: false
    t.string "manifest_digest", limit: 64, null: false
    t.integer "item_count", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "bulk_change_decision"
    t.index ["expires_at"], name: "raa_selections_expiry"
    t.index ["tenant_ref", "actor_ref", "created_at"], name: "raa_selections_owner"
    t.check_constraint "bulk_change_decision IN ('confirm', 'dismiss')", name: "raa_bulk_change_decision"
    t.check_constraint "item_count BETWEEN 1 AND 10000", name: "raa_selections_count"
  end

  create_table "rails_ai_admin_task_events", force: :cascade do |t|
    t.string "task_id", limit: 36, null: false
    t.string "actor_ref", limit: 150, null: false
    t.string "event_type", limit: 40, null: false
    t.string "code", limit: 64
    t.string "message", limit: 300, null: false
    t.datetime "created_at", null: false
    t.index ["task_id", "created_at", "id"], name: "raa_task_events_timeline"
  end

  create_table "rails_ai_admin_tasks", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "tenant_ref", limit: 150, null: false
    t.string "created_by_actor_ref", limit: 150, null: false
    t.string "assigned_to_actor_ref", limit: 150
    t.string "kind", limit: 32, null: false
    t.string "status", limit: 32, default: "open", null: false
    t.string "title", limit: 160, null: false
    t.string "resource_key", limit: 64
    t.string "operation", limit: 80
    t.string "chat_id", limit: 64
    t.string "operation_run_id", limit: 36
    t.string "selection_id", limit: 36
    t.string "surface_id", limit: 64
    t.json "summary_metadata", default: {}, null: false
    t.datetime "expires_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["operation_run_id"], name: "raa_tasks_operation_run", unique: true
    t.index ["selection_id"], name: "raa_tasks_selection"
    t.index ["tenant_ref", "created_by_actor_ref", "updated_at"], name: "raa_tasks_creator"
    t.index ["tenant_ref", "status", "updated_at"], name: "raa_tasks_tenant_status"
    t.check_constraint "kind IN ('change_review', 'bulk_job', 'quality_remediation', 'import', 'recipe_run')", name: "raa_tasks_kind"
    t.check_constraint "status IN ('open', 'awaiting_approval', 'executing', 'verifying', 'succeeded', 'partially_failed', 'failed', 'cancelled', 'expired')", name: "raa_tasks_status"
  end

  create_table "rails_ai_admin_work_items", id: { type: :string, limit: 36 }, force: :cascade do |t|
    t.string "operation_run_id", limit: 36, null: false
    t.string "work_key", null: false
    t.string "kind", null: false
    t.string "handler_version", null: false
    t.string "payload_digest", null: false
    t.json "payload", default: {}, null: false
    t.string "status", default: "pending", null: false
    t.bigint "expected_version"
    t.integer "generation", default: 0, null: false
    t.integer "attempts", default: 0, null: false
    t.integer "effect_generation"
    t.string "effect_digest", limit: 64
    t.string "lease_owner", limit: 36
    t.datetime "lease_expires_at"
    t.datetime "next_attempt_at"
    t.datetime "effect_started_at"
    t.datetime "completed_at"
    t.datetime "deadline_at", null: false
    t.string "last_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["operation_run_id", "work_key"], name: "raa_work_intent_key", unique: true
    t.index ["status", "deadline_at"], name: "raa_work_deadline"
    t.index ["status", "lease_expires_at"], name: "raa_work_lease"
    t.index ["status", "next_attempt_at"], name: "raa_work_pending"
    t.check_constraint "status IN ('pending', 'running', 'succeeded', 'failed', 'cancelled', 'reconciliation_required')", name: "raa_work_status"
  end

  create_table "segments", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "name", null: false
    t.json "predicate", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "id"], name: "index_segments_on_workspace_id_and_id", unique: true
    t.index ["workspace_id"], name: "index_segments_on_workspace_id"
  end

  create_table "sequence_enrollments", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "sequence_id", null: false
    t.integer "sequence_version_id", null: false
    t.integer "source_delivery_id"
    t.integer "source_attempt_id"
    t.string "notification_id", null: false
    t.datetime "occurred_at"
    t.integer "contact_id", null: false
    t.integer "channel_identity_id", null: false
    t.integer "address_version", null: false
    t.datetime "period_start"
    t.integer "current_step_id"
    t.datetime "due_at"
    t.string "status", null: false
    t.string "reason"
    t.integer "changed_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["changed_by_id"], name: "index_sequence_enrollments_on_changed_by_id"
    t.index ["sequence_id", "contact_id"], name: "one_open_enrollment", unique: true, where: "status IN ('running','paused')"
    t.index ["sequence_id", "notification_id"], name: "one_connector_enrollment", unique: true, where: "source_delivery_id IS NULL"
    t.index ["sequence_id", "period_start"], name: "sequence_usage"
    t.index ["sequence_id", "source_attempt_id", "notification_id"], name: "one_sequence_notification", unique: true
    t.index ["sequence_id", "source_delivery_id"], name: "one_sequence_trigger", unique: true
    t.index ["sequence_version_id", "period_start", "contact_id"], name: "one_member_per_window", unique: true
    t.index ["status", "due_at"], name: "index_sequence_enrollments_on_status_and_due_at"
    t.index ["workspace_id", "sequence_version_id", "id", "contact_id", "channel_identity_id", "address_version"], name: "enrolled_identity_key", unique: true
    t.check_constraint "(source_delivery_id IS NULL AND source_attempt_id IS NULL) OR (source_delivery_id IS NOT NULL AND source_attempt_id IS NOT NULL)", name: "sequence_source_pair"
    t.check_constraint "(status IN ('held','suppressed') AND period_start IS NULL AND current_step_id IS NULL AND due_at IS NULL) OR\n        (status NOT IN ('held','suppressed') AND period_start IS NOT NULL AND current_step_id IS NOT NULL AND due_at IS NOT NULL AND occurred_at IS NOT NULL)"
    t.check_constraint "status IN ('running','paused','stopped','completed','held','suppressed')"
  end

  create_table "sequence_steps", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "sequence_id", null: false
    t.integer "sequence_version_id", null: false
    t.integer "channel_account_id", null: false
    t.integer "position", null: false
    t.integer "offset_minutes", null: false
    t.integer "expires_minutes"
    t.string "topic", null: false
    t.string "subject", null: false
    t.text "body_markdown", null: false
    t.string "email_format", null: false
    t.index ["sequence_version_id", "position"], name: "index_sequence_steps_on_sequence_version_id_and_position", unique: true
    t.index ["workspace_id", "sequence_version_id", "id", "channel_account_id"], name: "step_sender_key", unique: true
    t.index ["workspace_id", "sequence_version_id", "id"], name: "idx_on_workspace_id_sequence_version_id_id_0c61ee0ae1", unique: true
    t.check_constraint "position > 0 AND offset_minutes >= 0 AND (expires_minutes IS NULL OR expires_minutes > offset_minutes)"
  end

  create_table "sequence_versions", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "sequence_id", null: false
    t.integer "revision", null: false
    t.integer "source_account_id"
    t.string "source_topic", null: false
    t.integer "segment_id"
    t.datetime "starts_at", null: false
    t.datetime "ends_at"
    t.boolean "until_revoked", null: false
    t.integer "period_hours", null: false
    t.integer "period_limit", null: false
    t.boolean "expand_now", default: false, null: false
    t.json "intent", null: false
    t.string "intent_digest", null: false
    t.string "status", default: "pending", null: false
    t.integer "submitted_by_id", null: false
    t.integer "decided_by_id"
    t.datetime "decided_at"
    t.integer "revoked_by_id"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "connector_source"
    t.index ["decided_by_id"], name: "index_sequence_versions_on_decided_by_id"
    t.index ["revoked_by_id"], name: "index_sequence_versions_on_revoked_by_id"
    t.index ["sequence_id", "revision"], name: "index_sequence_versions_on_sequence_id_and_revision", unique: true
    t.index ["sequence_id"], name: "one_current_sequence_version", unique: true, where: "status IN ('pending','approved')"
    t.index ["submitted_by_id"], name: "index_sequence_versions_on_submitted_by_id"
    t.index ["workspace_id", "connector_source", "status"], name: "sequence_connector"
    t.index ["workspace_id", "sequence_id", "id"], name: "index_sequence_versions_on_workspace_id_and_sequence_id_and_id", unique: true
    t.index ["workspace_id", "source_account_id", "source_topic", "status"], name: "sequence_source"
    t.check_constraint "(source_account_id IS NOT NULL AND connector_source IS NULL) OR (source_account_id IS NULL AND connector_source IS NOT NULL AND source_topic IN ('order_paid', 'checkout_expired'))", name: "sequence_source_kind"
    t.check_constraint "(until_revoked = 1 AND ends_at IS NULL) OR (until_revoked = 0 AND ends_at IS NOT NULL AND ends_at > starts_at)"
    t.check_constraint "period_hours > 0 AND period_limit > 0 AND revision > 0"
    t.check_constraint "status != 'approved' OR (decided_by_id IS NOT NULL AND decided_at IS NOT NULL)"
    t.check_constraint "status IN ('pending','approved','rejected','revoked','superseded')"
  end

  create_table "sequences", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "name", null: false
    t.datetime "period_start"
    t.integer "period_hours"
    t.integer "period_limit"
    t.integer "next_hours"
    t.integer "next_limit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "id"], name: "index_sequences_on_workspace_id_and_id", unique: true
    t.index ["workspace_id"], name: "index_sequences_on_workspace_id"
    t.check_constraint "period_start IS NULL OR (period_hours > 0 AND period_limit > 0 AND next_hours > 0 AND next_limit > 0)"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "suppressions", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "channel_type", null: false
    t.string "address_digest", null: false
    t.string "topic", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "channel_type", "address_digest", "topic"], name: "index_suppressions_on_target", unique: true
    t.index ["workspace_id"], name: "index_suppressions_on_workspace_id"
  end

  create_table "tracking_consents", force: :cascade do |t|
    t.integer "marketing_permission_id", null: false
    t.integer "recorded_by_id", null: false
    t.integer "revoked_by_id"
    t.string "reference", null: false
    t.text "source", null: false
    t.datetime "granted_at", null: false
    t.datetime "retain_until", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["marketing_permission_id"], name: "index_tracking_consents_on_marketing_permission_id"
    t.index ["marketing_permission_id"], name: "one_current_tracking_consent", unique: true, where: "revoked_at IS NULL"
    t.index ["recorded_by_id"], name: "index_tracking_consents_on_recorded_by_id"
    t.index ["reference"], name: "index_tracking_consents_on_reference", unique: true
    t.index ["revoked_by_id"], name: "index_tracking_consents_on_revoked_by_id"
    t.check_constraint "(revoked_at IS NULL) = (revoked_by_id IS NULL) AND retain_until > granted_at"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.string "locale", default: "en", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  create_table "workspace_invitations", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "issuer_membership_id", null: false
    t.text "email_address", null: false
    t.string "role", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_workspace_invitations_on_token_digest", unique: true
    t.index ["workspace_id", "expires_at"], name: "index_workspace_invitations_on_workspace_id_and_expires_at", where: "used_at IS NULL AND revoked_at IS NULL"
    t.index ["workspace_id", "issuer_membership_id"], name: "idx_on_workspace_id_issuer_membership_id_d3e62bba82"
    t.check_constraint "role IN ('viewer', 'editor')"
    t.check_constraint "used_at IS NULL OR revoked_at IS NULL"
  end

  create_table "workspaces", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  add_foreign_key "address_suppressions", "workspaces"
  add_foreign_key "broadcast_approvals", "broadcasts"
  add_foreign_key "broadcast_approvals", "users", column: "decided_by_id"
  add_foreign_key "broadcast_approvals", "users", column: "revoked_by_id"
  add_foreign_key "broadcast_approvals", "users", column: "scheduled_by_id"
  add_foreign_key "broadcast_approvals", "users", column: "submitted_by_id"
  add_foreign_key "broadcast_links", "broadcasts", on_delete: :cascade
  add_foreign_key "broadcast_recipients", "broadcasts", column: ["workspace_id", "broadcast_id"], primary_key: ["workspace_id", "id"], on_delete: :cascade
  add_foreign_key "broadcasts", "channel_accounts", column: ["workspace_id", "channel_account_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "broadcasts", "segments", column: ["workspace_id", "segment_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "broadcasts", "workspaces"
  add_foreign_key "channel_accounts", "workspaces"
  add_foreign_key "channel_identities", "contacts", column: ["workspace_id", "contact_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "channel_identities", "workspaces"
  add_foreign_key "contact_deletions", "workspaces", on_delete: :cascade
  add_foreign_key "contact_exports", "users", on_delete: :cascade
  add_foreign_key "contact_exports", "workspaces", on_delete: :cascade
  add_foreign_key "contact_topic_opt_outs", "contacts", column: ["workspace_id", "contact_id"], primary_key: ["workspace_id", "id"], on_delete: :cascade
  add_foreign_key "contacts", "workspaces"
  add_foreign_key "deliveries", "broadcast_approvals", column: ["broadcast_id", "broadcast_approval_id"], primary_key: ["broadcast_id", "id"]
  add_foreign_key "deliveries", "broadcasts", column: ["workspace_id", "broadcast_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "deliveries", "channel_accounts", column: ["workspace_id", "channel_account_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "deliveries", "sequence_enrollments", column: ["workspace_id", "sequence_version_id", "sequence_enrollment_id", "contact_id", "channel_identity_id", "address_version"], primary_key: ["workspace_id", "sequence_version_id", "id", "contact_id", "channel_identity_id", "address_version"]
  add_foreign_key "deliveries", "sequence_steps", column: ["workspace_id", "sequence_version_id", "sequence_step_id", "channel_account_id"], primary_key: ["workspace_id", "sequence_version_id", "id", "channel_account_id"]
  add_foreign_key "delivery_attempts", "deliveries"
  add_foreign_key "delivery_attempts", "delivery_attempts", column: ["delivery_id", "retry_of_id"], primary_key: ["delivery_id", "id"]
  add_foreign_key "delivery_attempts", "users", column: "authorized_by_id"
  add_foreign_key "delivery_receipts", "delivery_attempts"
  add_foreign_key "draft_proposals", "broadcasts"
  add_foreign_key "draft_proposals", "mcp_tokens", on_delete: :nullify
  add_foreign_key "draft_proposals", "memberships", on_delete: :nullify
  add_foreign_key "draft_proposals", "users"
  add_foreign_key "draft_proposals", "workspaces"
  add_foreign_key "engagement_events", "broadcast_links"
  add_foreign_key "engagement_events", "delivery_attempts", on_delete: :cascade
  add_foreign_key "engagement_events", "tracking_consents", on_delete: :cascade
  add_foreign_key "instance_bootstraps", "users", column: "operator_id"
  add_foreign_key "llm_settings", "workspaces"
  add_foreign_key "manual_email_opt_outs", "contact_topic_opt_outs", on_delete: :cascade
  add_foreign_key "manual_email_opt_outs", "users", column: "recorded_by_id"
  add_foreign_key "marketing_permissions", "channel_identities", on_delete: :cascade
  add_foreign_key "marketing_permissions", "users", column: "recorded_by_id"
  add_foreign_key "mcp_tokens", "memberships", column: ["workspace_id", "user_id", "membership_id"], primary_key: ["workspace_id", "user_id", "id"], on_delete: :cascade
  add_foreign_key "mcp_tokens", "oauth_access_tokens", on_delete: :cascade
  add_foreign_key "memberships", "users"
  add_foreign_key "memberships", "workspaces"
  add_foreign_key "oauth_access_grants", "memberships", column: ["workspace_id", "resource_owner_id", "membership_id"], primary_key: ["workspace_id", "user_id", "id"], on_delete: :cascade
  add_foreign_key "oauth_access_grants", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_grants", "users", column: "resource_owner_id"
  add_foreign_key "oauth_access_grants", "workspaces"
  add_foreign_key "oauth_access_tokens", "memberships", column: ["workspace_id", "resource_owner_id", "membership_id"], primary_key: ["workspace_id", "user_id", "id"], on_delete: :cascade
  add_foreign_key "oauth_access_tokens", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_tokens", "users", column: "resource_owner_id"
  add_foreign_key "oauth_access_tokens", "workspaces"
  add_foreign_key "rails_ai_admin_batch_items", "rails_ai_admin_operation_runs", column: "operation_run_id"
  add_foreign_key "rails_ai_admin_batch_items", "rails_ai_admin_operation_runs", column: "parent_run_id"
  add_foreign_key "rails_ai_admin_batch_items", "rails_ai_admin_selection_items", column: "selection_item_id"
  add_foreign_key "rails_ai_admin_import_rows", "rails_ai_admin_import_drafts", column: "draft_id", on_delete: :cascade
  add_foreign_key "rails_ai_admin_operation_runs", "rails_ai_admin_audit_events", column: "audit_event_id"
  add_foreign_key "rails_ai_admin_operation_runs", "rails_ai_admin_operation_runs", column: "compensates_run_id", on_delete: :nullify
  add_foreign_key "rails_ai_admin_operation_runs", "rails_ai_admin_operation_runs", column: "parent_run_id"
  add_foreign_key "rails_ai_admin_operation_runs", "rails_ai_admin_operation_runs", column: "retry_of_run_id", on_delete: :nullify
  add_foreign_key "rails_ai_admin_operation_runs", "rails_ai_admin_selections", column: "selection_id"
  add_foreign_key "rails_ai_admin_recipe_runs", "rails_ai_admin_recipes", column: "recipe_id"
  add_foreign_key "rails_ai_admin_selection_items", "rails_ai_admin_selections", column: "selection_id"
  add_foreign_key "rails_ai_admin_task_events", "rails_ai_admin_tasks", column: "task_id", on_delete: :cascade
  add_foreign_key "rails_ai_admin_tasks", "rails_ai_admin_operation_runs", column: "operation_run_id", on_delete: :cascade
  add_foreign_key "rails_ai_admin_tasks", "rails_ai_admin_selections", column: "selection_id", on_delete: :nullify
  add_foreign_key "rails_ai_admin_work_items", "rails_ai_admin_operation_runs", column: "operation_run_id"
  add_foreign_key "segments", "workspaces"
  add_foreign_key "sequence_enrollments", "delivery_attempts", column: ["source_delivery_id", "source_attempt_id"], primary_key: ["delivery_id", "id"]
  add_foreign_key "sequence_enrollments", "sequence_steps", column: ["workspace_id", "sequence_version_id", "current_step_id"], primary_key: ["workspace_id", "sequence_version_id", "id"]
  add_foreign_key "sequence_enrollments", "sequence_versions", column: ["workspace_id", "sequence_id", "sequence_version_id"], primary_key: ["workspace_id", "sequence_id", "id"]
  add_foreign_key "sequence_enrollments", "users", column: "changed_by_id"
  add_foreign_key "sequence_steps", "channel_accounts", column: ["workspace_id", "channel_account_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "sequence_steps", "sequence_versions", column: ["workspace_id", "sequence_id", "sequence_version_id"], primary_key: ["workspace_id", "sequence_id", "id"]
  add_foreign_key "sequence_versions", "channel_accounts", column: ["workspace_id", "source_account_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "sequence_versions", "segments", column: ["workspace_id", "segment_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "sequence_versions", "sequences", column: ["workspace_id", "sequence_id"], primary_key: ["workspace_id", "id"]
  add_foreign_key "sequence_versions", "users", column: "decided_by_id"
  add_foreign_key "sequence_versions", "users", column: "revoked_by_id"
  add_foreign_key "sequence_versions", "users", column: "submitted_by_id"
  add_foreign_key "sequences", "workspaces"
  add_foreign_key "sessions", "users"
  add_foreign_key "suppressions", "workspaces"
  add_foreign_key "tracking_consents", "marketing_permissions", on_delete: :cascade
  add_foreign_key "tracking_consents", "users", column: "recorded_by_id"
  add_foreign_key "tracking_consents", "users", column: "revoked_by_id"
  add_foreign_key "workspace_invitations", "memberships", column: ["workspace_id", "issuer_membership_id"], primary_key: ["workspace_id", "id"], on_delete: :cascade
  add_foreign_key "workspace_invitations", "workspaces", on_delete: :cascade
end
