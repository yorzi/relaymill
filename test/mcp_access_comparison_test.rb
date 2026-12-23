# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "sqlite3"
require "tmpdir"
require "fileutils"
require "digest"

class McpAccessComparisonTest < Minitest::Test
  COMMAND = File.expand_path("../bin/compare-mcp-access", __dir__)

  def setup
    @directory = Dir.mktmpdir("compare access #")
    @source = File.join(@directory, "source?mode=rw")
    @review = File.join(@directory, "review%23")
    SQLite3::Database.open(@source) do |db|
      # No secret or digest columns. The comparison needs only decision metadata.
      db.execute_batch(<<~SQL)
        CREATE TABLE instance_bootstraps (id INTEGER PRIMARY KEY, operator_id INTEGER);
        CREATE TABLE users (id INTEGER PRIMARY KEY, created_at TEXT);
        CREATE TABLE memberships (id INTEGER PRIMARY KEY, user_id, workspace_id, role, approver, created_at);
        CREATE TABLE mcp_tokens (id INTEGER PRIMARY KEY, user_id, workspace_id, membership_id,
          oauth_access_token_id, writable, broadcast_submission, broadcast_scheduling, created_at, expires_at, revoked_at);
        CREATE TABLE oauth_applications (id INTEGER PRIMARY KEY, scopes, confidential, issuer, created_at);
        CREATE TABLE oauth_access_tokens (id INTEGER PRIMARY KEY, application_id, resource_owner_id,
          workspace_id, membership_id, resource, scopes, broadcast_submission, broadcast_scheduling, created_at, expires_in, revoked_at);
        CREATE TABLE oauth_access_grants (id INTEGER PRIMARY KEY, application_id, resource_owner_id,
          workspace_id, membership_id, resource, scopes, broadcast_submission, broadcast_scheduling, created_at, expires_in, revoked_at);
        INSERT INTO instance_bootstraps VALUES (1, 1);
        INSERT INTO users VALUES (1, '2026-01-01 00:00:00');
        INSERT INTO memberships VALUES (1, 1, 1, 'editor', 0, 'original');
        INSERT INTO mcp_tokens VALUES (1, 1, 1, 1, NULL, 1, 1, 0, 'original', 'expiry', NULL);
        INSERT INTO mcp_tokens VALUES (2, 1, 1, 1, 1, 1, 0, 1, 'later', 'expiry', NULL);
        INSERT INTO oauth_applications VALUES (1, 'mcp:write', 0, 'private-marker', 'original');
        INSERT INTO oauth_access_tokens VALUES (1, 1, 1, 1, 1, 'private-marker', 'mcp:write', 0, 1, 'earlier', 3600, NULL);
        INSERT INTO oauth_access_grants SELECT * FROM oauth_access_tokens;
      SQL
    end
    FileUtils.copy_file(@source, @review)
  end

  def teardown
    FileUtils.remove_entry_secure(@directory)
  end

  def test_matches_offline_copies_without_adding_files_or_revealing_values
    output = compare(0)
    assert_includes output, "No differences in the selected metadata"
    assert_includes output, "Keep dispatch paused"
    assert_equal 5, output.scan("source_only=0 review_only=0 changed=0").size
  end

  def test_detects_hidden_revocation_with_otherwise_unchanged_counts
    edit(@source, "UPDATE oauth_access_tokens SET revoked_at = 'later'")
    assert_includes compare(1), "oauth_access_tokens source_only=0 review_only=0 changed=1"
    edit(@review, "UPDATE oauth_access_tokens SET revoked_at = 'reapplied'")
    compare(0)
  end

  def test_counts_role_choice_code_and_registration_differences_in_each_direction
    edit(@source, <<~SQL)
      UPDATE memberships SET role = 'viewer', approver = 1;
      UPDATE mcp_tokens SET broadcast_submission = 0 WHERE id = 1;
      UPDATE mcp_tokens SET revoked_at = 'later' WHERE id = 2;
      DELETE FROM oauth_access_grants;
      INSERT INTO oauth_applications VALUES (2, 'mcp:read', 0, 'private-marker', 'later');
    SQL
    output = compare(1)
    assert_includes output, "memberships source_only=0 review_only=0 changed=1"
    assert_includes output, "mcp_tokens source_only=0 review_only=0 changed=2"
    assert_includes output, "oauth_access_grants source_only=0 review_only=1 changed=0"
    assert_includes output, "oauth_applications source_only=1 review_only=0 changed=0"
    refute_includes output, "No differences"
  end

  def test_refuses_same_store_missing_file_links_and_sidecars
    compare(2, @source, @source)
    compare(2, @source, @review + ".missing")
    File.symlink(@review, @review + ".link")
    compare(2, @source, @review + ".link")
    %w[-wal -journal -shm].each do |suffix|
      File.write(@review + suffix, "")
      compare(2)
      File.unlink(@review + suffix)
    end
  end

  def test_refuses_a_different_operator_or_an_incomplete_schema_before_printing_counts
    edit(@review, "UPDATE users SET created_at = 'different'")
    compare(2)
    FileUtils.copy_file(@source, @review)
    edit(@source, "DROP TABLE oauth_access_grants")
    compare(2)
  end

  def test_offline_entry_works_without_the_source_checkout
    entry = File.expand_path("../lib/relay_mill/compare-mcp-access", __dir__)
    assert File.executable?(entry)
    assert File.identical?(entry, COMMAND)
    refute File.symlink?(entry)
    prepare_review
    isolated = File.join(@directory, "standalone")
    FileUtils.copy_file(entry, isolated)
    out, err, status = Open3.capture3(RbConfig.ruby, isolated, "--restore-review", @source, @review, chdir: @directory)
    assert_equal 0, status.exitstatus
    assert_empty err
    assert_equal review(0), out
  end

  def test_restore_review_holds_any_session_even_when_both_copies_match
    prepare_review
    [ @source, @review ].each { |path| edit(path, "INSERT INTO sessions VALUES (42)") }
    compare(0)
    result = review(1)
    assert_includes result, "review_sessions present=1"
    assert_includes result, "scheduled_broadcasts source_only=0 review_only=0 changed=0 source_total=1 review_total=1"
    refute_includes result, "No differences"
    edit(@review, "DELETE FROM sessions")
    result = review(0)
    assert_includes result, "review_sessions present=0"
    assert_includes result, "Keep dispatch paused"
    assert_includes result, "Review each remaining schedule"
    edit(@review, "UPDATE mcp_tokens SET revoked_at = 'later' WHERE id = 1")
    assert_includes review(1), "mcp_tokens source_only=0 review_only=0 changed=1"
  end

  def test_restore_review_detects_same_count_schedule_changes
    prepare_review
    [
      "UPDATE broadcasts SET scheduled_at = 'earlier'",
      "UPDATE broadcast_approvals SET decided_by_id = 3",
      "UPDATE broadcast_approvals SET scheduled_by_id = 3",
      "UPDATE broadcast_approvals SET intent_digest = 'private-marker-different'",
      "UPDATE broadcasts SET workspace_id = 5"
    ].each do |change|
      FileUtils.copy_file(@source, @review)
      edit(@review, change)
      assert_includes review(1), "scheduled_broadcasts source_only=0 review_only=0 changed=1 source_total=1 review_total=1"
    end
  end

  def test_restore_review_distinguishes_new_schedules_from_cancelled_and_started_work
    prepare_review
    edit(@source, "UPDATE broadcast_approvals SET status = 'revoked'")
    assert_includes review(1), "scheduled_broadcasts source_only=0 review_only=1 changed=0 source_total=0 review_total=1"
    edit(@source, "UPDATE broadcast_approvals SET status = 'approved', schedule_state = 'sending'")
    assert_includes review(1), "scheduled_broadcasts source_only=0 review_only=1 changed=0"
    edit(@review, "UPDATE broadcast_approvals SET schedule_state = NULL")
    assert_includes review(0), "scheduled_broadcasts source_only=0 review_only=0 changed=0 source_total=0 review_total=0"
    edit(@source, "UPDATE broadcast_approvals SET schedule_state = 'scheduled'")
    assert_includes review(1), "scheduled_broadcasts source_only=1 review_only=0 changed=0 source_total=1 review_total=0"
  end

  def test_review_invitations_hold_both_review_modes_only_on_the_restored_copy
    prepare_deliveries
    baseline = [ review(0), delivery_review(0) ]
    edit(@source, <<~SQL)
      CREATE TABLE workspace_invitations (id INTEGER PRIMARY KEY, used_at, revoked_at, expires_at);
      INSERT INTO workspace_invitations VALUES (1, NULL, NULL, '2000-01-01'),
        (2, NULL, NULL, '2099-01-01'), (3, 'private-marker', NULL, NULL), (4, NULL, 'private-marker', NULL);
    SQL
    assert_equal baseline, [ review(0), delivery_review(0) ]
    FileUtils.copy_file(@source, @review)
    compare(0)
    [ review(1), delivery_review(1) ].each { |report| assert_includes report, "review_invitations present=2" }
    edit(@review, "UPDATE workspace_invitations SET revoked_at = 'private-marker' WHERE used_at IS NULL")
    assert_equal baseline, [ review(0), delivery_review(0) ]
  end

  def test_review_invitations_reject_a_missing_migrated_table_or_an_incomplete_schema
    prepare_review
    edit(@review, <<~SQL)
      CREATE TABLE schema_migrations (version TEXT);
      INSERT INTO schema_migrations VALUES ('20261223000100');
    SQL
    review(2)
    edit(@review, "CREATE TABLE workspace_invitations (used_at)")
    review(2)
    compare(0)
  end

  def test_manual_email_opt_outs_compare_legacy_and_new_stores_in_both_directions
    prepare_deliveries
    prepare_suppressions
    baseline = suppression_review(0)
    add_manual_table(@source)
    assert_equal baseline, suppression_review(0)
    edit(@source, "INSERT INTO manual_email_opt_outs VALUES (1, 1, 1, 'phone', 'original', 'original')")
    delivery_review(0)
    assert_includes suppression_review(1), "manual_email_opt_outs source_only=1 review_only=0 changed=0"
    assert_includes scope_review(1, @review, @source), "manual_email_opt_outs source_only=0 review_only=1 changed=0"
    FileUtils.copy_file(@source, @review)
    edit(@review, "UPDATE manual_email_opt_outs SET id = 42, updated_at = 'replayed'")
    assert_equal baseline, suppression_review(0)
    edit(@review, <<~SQL)
      PRAGMA foreign_keys=OFF;
      UPDATE contact_topic_opt_outs SET id = 9;
      UPDATE manual_email_opt_outs SET contact_topic_opt_out_id = 9;
    SQL
    result = scope_review(1)
    assert_includes result, "contact_topic_opt_outs source_only=1 review_only=1 changed=0"
    assert_includes result, "contact_withdrawal_scopes source_only=0 review_only=0"
    refute_includes result, "manual_email_opt_outs"
  end

  def test_manual_email_opt_outs_detect_changed_actor_source_and_original_time_even_without_scope_details
    prepare_consents
    add_manual_table(@source)
    edit(@source, <<~SQL)
      INSERT INTO users VALUES (2, 'private-marker');
      INSERT INTO manual_email_opt_outs VALUES (1, 1, 1, 'in_person', 'original', 'original');
    SQL
    [ "recorded_by_id = 2", "source = 'support'", "created_at = 'private-marker'" ].each do |change|
      FileUtils.copy_file(@source, @review)
      edit(@review, "UPDATE manual_email_opt_outs SET #{change}")
      [ suppression_review(1), consent_review(1) ].each do |result|
        assert_includes result, "manual_email_opt_outs source_only=0 review_only=0 changed=1"
        refute_includes result, "in_person"
      end
    end
  end

  def test_manual_email_opt_outs_follow_the_original_topic_and_contact_not_local_row_numbers
    prepare_deliveries
    prepare_suppressions
    add_manual_table(@source)
    edit(@source, <<~SQL)
      INSERT INTO contacts VALUES (2);
      INSERT INTO contact_topic_opt_outs VALUES (2, 1, 1, 'email', '*', 'a', 'b'),
        (3, 1, 2, 'email', 'private-marker-topic', 'a', 'b');
      INSERT INTO manual_email_opt_outs VALUES (1, 1, 1, 'email', 'original', 'original');
    SQL
    FileUtils.copy_file(@source, @review)
    [ 2, 3 ].each do |other|
      edit(@review, "UPDATE manual_email_opt_outs SET contact_topic_opt_out_id = #{other}")
      assert_includes scope_review(1), "manual_email_opt_outs source_only=1 review_only=1 changed=0"
    end
  end

  def test_manual_email_opt_outs_refuse_damaged_or_ambiguous_evidence_without_partial_output
    prepare_deliveries
    prepare_suppressions
    add_manual_table(@source)
    edit(@source, "INSERT INTO manual_email_opt_outs VALUES (1, 1, 1, 'email', 'a', 'b')")
    [
      "UPDATE manual_email_opt_outs SET recorded_by_id = 7",
      "UPDATE manual_email_opt_outs SET contact_topic_opt_out_id = 9",
      "UPDATE manual_email_opt_outs SET source = 'private-marker'",
      "UPDATE contact_topic_opt_outs SET channel_type = 'sms'",
      "INSERT INTO manual_email_opt_outs VALUES (2, 1, 1, 'phone', 'a', 'b')",
      "DROP TABLE manual_email_opt_outs; CREATE TABLE manual_email_opt_outs (id INTEGER)",
      "DROP TABLE manual_email_opt_outs; CREATE TABLE schema_migrations (version TEXT); INSERT INTO schema_migrations VALUES ('20261223000200')"
    ].each do |change|
      FileUtils.copy_file(@source, @review)
      edit(@review, "PRAGMA foreign_keys=OFF; #{change}")
      suppression_review(2)
    end
  end

  def test_restore_review_refuses_missing_tables_and_orphan_schedules_without_partial_counts
    review(2)
    prepare_review
    edit(@review, "DELETE FROM broadcasts")
    review(2)
    FileUtils.copy_file(@source, @review)
    edit(@source, "DROP TABLE broadcasts")
    review(2)
    FileUtils.copy_file(@review, @source)
    edit(@review, "DROP TABLE sessions")
    review(2)
    compare(0)
  end

  def test_delivery_review_holds_matching_unconfirmed_and_waiting_marketing_rows
    prepare_deliveries
    edit(@source, <<~SQL)
      UPDATE deliveries SET status = 'unknown' WHERE id = 1;
      INSERT INTO deliveries (id, marketing, status, broadcast_id) VALUES (2, 1, 'claiming', 4), (3, 0, 'claiming', 4);
    SQL
    FileUtils.copy_file(@source, @review)
    review(0)
    result = delivery_review(1)
    assert_includes result, "deliveries source_only=0 review_only=0 changed=0"
    assert_includes result, "source_email awaiting_submission=1 unconfirmed=1"
    assert_includes result, "review_email awaiting_submission=1 unconfirmed=1"
    assert_includes result, "Keep dispatch paused"
    assert_includes result, "Do not resend unconfirmed email"
  end

  def test_delivery_review_covers_settled_attempts_receipts_and_retries_with_matching_row_counts
    prepare_deliveries
    result = delivery_review(0)
    assert_includes result, "review_email awaiting_submission=0 unconfirmed=0"
    assert_includes result, "Keep dispatch paused"
    edit(@source, <<~SQL)
      UPDATE deliveries SET sequence_step_id = 5;
      UPDATE delivery_attempts SET provider_message_id = 'private-marker-changed';
      UPDATE delivery_receipts SET event = 'complained';
    SQL
    result = delivery_review(1)
    %w[deliveries delivery_attempts delivery_receipts].each do |table|
      assert_includes result, "#{table} source_only=0 review_only=0 changed=1"
    end
    FileUtils.copy_file(@review, @source)
    edit(@review, "UPDATE delivery_attempts SET unsubscribed_at = 'later'")
    assert_includes delivery_review(1), "delivery_attempts source_only=0 review_only=0 changed=1"
    edit(@source, <<~SQL)
      DELETE FROM delivery_receipts;
      INSERT INTO delivery_attempts (id, delivery_id, retry_of_id, authorized_by_id) VALUES (2, 1, 1, 9);
    SQL
    result = delivery_review(1)
    assert_includes result, "delivery_attempts source_only=1 review_only=0 changed=1"
    assert_includes result, "delivery_receipts source_only=0 review_only=1 changed=0"
  end

  def test_update_details_keep_timestamp_only_differences_on_hold
    prepare_deliveries
    edit(@source, "UPDATE deliveries SET updated_at = 'private-marker-first'")
    FileUtils.copy_file(@source, @review)
    refute_includes delivery_review(0), "delivery_updates"
    assert_includes update_details(0), "delivery_updates updated_at_only=0 status_changed=0 other_changed=0"
    edit(@review, "UPDATE deliveries SET updated_at = 'private-marker-later'")
    assert_includes delivery_review(1), "deliveries source_only=0 review_only=0 changed=1"
    result = update_details(1)
    assert_includes result, "deliveries source_only=0 review_only=0 changed=1"
    assert_includes result, "delivery_updates updated_at_only=1 status_changed=0 other_changed=0"
    assert_includes result, "Keep dispatch paused"
    assert_includes result, "Do not resend unconfirmed email"
  end

  def test_update_details_partition_common_rows_and_exclude_unpaired_ids
    prepare_deliveries
    edit(@source, <<~SQL)
      INSERT INTO deliveries (id, status) VALUES (2, 'delivered'), (4, 'delivered'), (6, 'delivered');
      UPDATE deliveries SET updated_at = 'first';
    SQL
    FileUtils.copy_file(@source, @review)
    edit(@review, <<~SQL)
      DELETE FROM deliveries WHERE id = 2;
      INSERT INTO deliveries (id, status) VALUES (3, 'delivered');
      UPDATE deliveries SET updated_at = 'private-marker-later';
      UPDATE deliveries SET status = 'complained', suppression_reason = 'private-marker' WHERE id = 4;
      UPDATE deliveries SET sequence_step_id = 23 WHERE id = 6;
    SQL
    result = update_details(1)
    assert_includes result, "deliveries source_only=1 review_only=1 changed=3"
    assert_includes result, "delivery_updates updated_at_only=1 status_changed=1 other_changed=1"
    edit(@review, "UPDATE deliveries SET created_at = 'private-marker-earlier' WHERE id = 1")
    assert_includes update_details(1), "delivery_updates updated_at_only=0 status_changed=1 other_changed=2"
    edit(@review, "DROP TABLE delivery_receipts")
    update_details(2)
  end

  def test_suppression_review_keeps_the_existing_report_and_detects_changed_scopes
    prepare_deliveries
    suppression_review(2)
    prepare_suppressions
    assert_includes suppression_review(0), "suppressions source_only=0 review_only=0 changed=0"
    edit(@review, <<~SQL)
      UPDATE address_suppressions SET reason = 'manual';
      UPDATE suppressions SET address_digest = 'private-marker-new';
      UPDATE contact_topic_opt_outs SET topic = '*';
    SQL
    refute_includes delivery_review(0), "suppressions "
    result = suppression_review(1)
    %w[address_suppressions suppressions contact_topic_opt_outs].each do |table|
      assert_includes result.lines(chomp: true), "#{table} source_only=0 review_only=0 changed=1"
    end
    assert_includes result, "Keep dispatch paused"
    assert_includes result, "deliveries source_only=0 review_only=0 changed=0"
  end

  def test_suppression_details_hold_time_changes_and_distinguish_changed_decisions
    prepare_deliveries
    prepare_suppressions
    edit(@review, <<~SQL)
      UPDATE address_suppressions SET created_at = 'new', updated_at = 'new';
      UPDATE suppressions SET updated_at = 'new';
      UPDATE contact_topic_opt_outs SET created_at = 'new';
    SQL
    refute_includes suppression_review(1), "timestamps_only"
    refute_includes update_details(0), "timestamps_only"
    result = suppression_details(1)
    assert_includes result, "Keep dispatch paused"
    %w[address_block_updates address_withdrawal_updates contact_withdrawal_updates].each do |label|
      assert_includes result.lines(chomp: true), "#{label} timestamps_only=1 decision_changed=0"
    end
    edit(@review, <<~SQL)
      UPDATE address_suppressions SET reason = 'manual';
      UPDATE suppressions SET address_digest = 'private-marker-changed';
      UPDATE contact_topic_opt_outs SET topic = '*';
    SQL
    result = suppression_details(1)
    %w[address_block_updates address_withdrawal_updates contact_withdrawal_updates].each do |label|
      assert_includes result.lines(chomp: true), "#{label} timestamps_only=0 decision_changed=1"
    end
    edit(@review, "DROP TABLE address_suppressions")
    suppression_details(2)
  end

  def test_suppression_details_count_paired_rows_once_and_honor_unpaired_ids
    prepare_deliveries
    prepare_suppressions
    edit(@source, <<~SQL)
      INSERT INTO address_suppressions VALUES (2, 1, 'email', 'private-marker-2', 'complaint', 'a', 'b');
      INSERT INTO address_suppressions VALUES (3, 1, 'email', 'private-marker-3', 'manual', 'a', 'b');
    SQL
    FileUtils.copy_file(@source, @review)
    edit(@review, <<~SQL)
      UPDATE address_suppressions SET id = 4 WHERE id = 2;
      UPDATE address_suppressions SET updated_at = 'later';
      UPDATE address_suppressions SET workspace_id = 2 WHERE id = 3;
    SQL
    result = suppression_details(1)
    assert_includes result, "address_suppressions source_only=1 review_only=1 changed=2"
    assert_includes result, "address_block_updates timestamps_only=1 decision_changed=1"
  end

  def test_suppression_review_covers_unpaired_rows_and_refuses_broken_history
    prepare_deliveries
    prepare_suppressions
    edit(@review, "DELETE FROM address_suppressions; UPDATE suppressions SET id = 2")
    edit(@source, "DELETE FROM contact_topic_opt_outs")
    result = compare(1, "--delivery-review", "--explain-updates", "--include-suppressions", @source, @review)
    assert_includes result, "delivery_updates updated_at_only=0 status_changed=0 other_changed=0"
    assert_includes result, "address_suppressions source_only=1 review_only=0 changed=0"
    assert_includes result, "suppressions source_only=1 review_only=1 changed=0"
    assert_includes result, "contact_topic_opt_outs source_only=0 review_only=1 changed=0"
    edit(@review, "PRAGMA foreign_keys=OFF; UPDATE contact_topic_opt_outs SET contact_id = 2")
    suppression_review(2)
    FileUtils.copy_file(@source, @review)
    edit(@source, "DROP TABLE suppressions")
    suppression_review(2)
    delivery_review(0)
  end

  def test_scope_review_distinguishes_reassigned_ids_from_a_later_withdrawal
    prepare_deliveries
    prepare_suppressions
    refute_includes suppression_details(0), "_scopes "
    assert_includes scope_review(0), "address_block_scopes source_only=0 review_only=0 reason_changed=0"
    edit(@review, <<~SQL)
      UPDATE address_suppressions SET id = 12;
      UPDATE suppressions SET id = 42, updated_at = 'new';
      UPDATE contact_topic_opt_outs SET id = 7;
    SQL
    same = scope_review(1)
    assert_includes same, "suppressions source_only=1 review_only=1 changed=0"
    assert_includes same, "address_block_scopes source_only=0 review_only=0 reason_changed=0"
    assert_includes same, "Keep dispatch paused"
    edit(@review, <<~SQL)
      INSERT INTO suppressions VALUES (1, 1, 'email', 'private-marker', '*', 'a', 'b');
      INSERT INTO contact_topic_opt_outs VALUES (1, 1, 1, 'email', '*', 'a', 'b');
    SQL
    later = scope_review(1)
    earlier = scope_review(1, @review, @source)
    %w[address contact].each do |type|
      assert_includes same, "#{type}_withdrawal_scopes source_only=0 review_only=0"
      assert_includes later, "#{type}_withdrawal_scopes source_only=0 review_only=1"
      assert_includes earlier, "#{type}_withdrawal_scopes source_only=1 review_only=0"
    end
  end

  def test_scope_review_checks_targets_across_workspaces_channels_and_reasons
    prepare_consents
    edit(@source, <<~SQL)
      INSERT INTO address_suppressions VALUES (2, 1, 'email', 'private-marker-2', 'manual', 'a', 'b');
      INSERT INTO contacts VALUES (10);
      INSERT INTO contact_topic_opt_outs VALUES (2, 1, 10, 'email', 'private-marker-topic', 'a', 'b');
    SQL
    FileUtils.copy_file(@source, @review)
    edit(@review, <<~SQL)
      UPDATE address_suppressions SET id = 10, reason = 'complaint' WHERE id = 1;
      UPDATE address_suppressions SET address_digest = 'private-marker-3' WHERE id = 2;
      UPDATE suppressions SET channel_type = 'sms';
      UPDATE contact_topic_opt_outs SET workspace_id = 2 WHERE id = 1;
    SQL
    out = compare(1, "--delivery-review", "--explain-updates", "--include-suppressions",
      "--include-consents", "--compare-scopes", @source, @review)
    assert_includes out, "address_block_scopes source_only=1 review_only=1 reason_changed=1"
    assert_includes out, "address_withdrawal_scopes source_only=1 review_only=1"
    assert_includes out, "contact_withdrawal_scopes source_only=1 review_only=1"
    assert_includes out, "tracking_consents source_only=0 review_only=0 changed=0"
  end

  def test_scope_review_refuses_ambiguous_or_incomplete_decisions_without_counts
    prepare_deliveries
    prepare_suppressions
    out, err, result = Open3.capture3(RbConfig.ruby, COMMAND, "--delivery-review", "--compare-scopes", @source, @review)
    assert_equal 2, result.exitstatus
    assert_empty out
    assert_includes err, "Usage:"
    [
      "INSERT INTO address_suppressions VALUES (2, 1, 'email', 'private-marker', 'manual', 'a', 'b')",
      "INSERT INTO suppressions SELECT 2, workspace_id, channel_type, address_digest, topic, 'a', 'b' FROM suppressions",
      "UPDATE contact_topic_opt_outs SET topic = NULL",
      "UPDATE suppressions SET workspace_id = 'private-marker'",
      "UPDATE address_suppressions SET reason = ''"
    ].each do |sql|
      FileUtils.copy_file(@source, @review)
      edit(@review, sql)
      scope_review(2)
    end
  end

  def test_consent_review_catches_subscription_and_tracking_changes_without_a_withdrawal
    prepare_consents
    consent_review(0)
    edit(@source, "UPDATE channel_identities SET subscribed = 0; UPDATE tracking_consents SET revoked_by_id = 1, revoked_at = 'later'")
    refute_includes suppression_details(0), "channel_identities"
    result = consent_review(1, explain: false)
    assert_includes result, "channel_identities source_only=0 review_only=0 changed=1"
    assert_includes result, "tracking_consents source_only=0 review_only=0 changed=1"
    assert_includes result, "marketing_permissions source_only=0 review_only=0 changed=0"
    assert_includes result, "Keep dispatch paused"
    refute_includes result, "consent_updates"
    edit(@review, "UPDATE channel_identities SET subscribed = 0; UPDATE tracking_consents SET revoked_by_id = 1, revoked_at = 'earlier'")
    # A different time changes the interval in which tracking was permitted.
    assert_includes consent_review(1), "consent_updates timestamps_only=0 decision_changed=1"
  end

  def test_consent_details_separate_record_times_from_grant_and_retention_dates
    prepare_consents
    edit(@review, <<~SQL)
      UPDATE channel_identities SET updated_at = 'later';
      UPDATE marketing_permissions SET created_at = 'later';
      UPDATE tracking_consents SET updated_at = 'later';
    SQL
    result = consent_review(1)
    %w[identity_updates permission_updates consent_updates].each do |label|
      assert_includes result, "#{label} timestamps_only=1 decision_changed=0"
    end
    edit(@review, <<~SQL)
      UPDATE channel_identities SET address_digest = 'changed', address_version = 2;
      UPDATE marketing_permissions SET granted_at = 'earlier';
      UPDATE tracking_consents SET retain_until = 'later';
    SQL
    result = consent_review(1)
    %w[identity_updates permission_updates consent_updates].each do |label|
      assert_includes result, "#{label} timestamps_only=0 decision_changed=1"
    end
  end

  def test_consent_review_checks_topic_version_evidence_and_missing_ids_in_both_directions
    prepare_consents
    edit(@source, <<~SQL)
      UPDATE marketing_permissions SET topic = 'other';
      INSERT INTO marketing_permissions SELECT 2, 1, 2, topic, granted_at, recorded_by_id, created_at, updated_at FROM marketing_permissions;
      UPDATE contact_deletions SET fingerprint = 'changed';
    SQL
    result = consent_review(1)
    assert_includes result, "marketing_permissions source_only=1 review_only=0 changed=1"
    assert_includes result, "permission_updates timestamps_only=0 decision_changed=1"
    assert_includes result, "contact_deletions source_only=0 review_only=0 changed=1"
    edit(@review, "UPDATE marketing_permissions SET topic = 'other', address_version = 3; DELETE FROM contact_deletions")
    edit(@source, "DELETE FROM tracking_consents")
    result = consent_review(1)
    assert_includes result, "marketing_permissions source_only=1 review_only=0 changed=1"
    assert_includes result, "tracking_consents source_only=0 review_only=1 changed=0"
    assert_includes result, "contact_deletions source_only=1 review_only=0 changed=0"
  end

  def test_consent_review_requires_suppressions_complete_schema_and_intact_references
    prepare_consents
    out, err, result = Open3.capture3(RbConfig.ruby, COMMAND, "--delivery-review", "--include-consents", @source, @review)
    assert_equal 2, result.exitstatus
    assert_empty out
    assert_includes err, "Usage:"
    edit(@review, "PRAGMA foreign_keys=OFF; UPDATE tracking_consents SET marketing_permission_id = 99")
    consent_review(2)
    FileUtils.copy_file(@source, @review)
    edit(@source, "DROP TABLE contact_deletions")
    consent_review(2)
    suppression_review(0)
  end

  def test_delivery_review_also_checks_access_sessions_and_unstarted_schedules
    prepare_deliveries
    edit(@review, <<~SQL)
      UPDATE mcp_tokens SET revoked_at = 'later' WHERE id = 1;
      INSERT INTO sessions VALUES (1);
      UPDATE broadcast_approvals SET status = 'revoked';
    SQL
    result = delivery_review(1)
    assert_includes result, "mcp_tokens source_only=0 review_only=0 changed=1"
    assert_includes result, "review_sessions present=1"
    assert_includes result, "scheduled_broadcasts source_only=1 review_only=0 changed=0"
  end

  def test_delivery_review_refuses_missing_history_and_orphan_receipts_without_partial_counts
    prepare_review
    delivery_review(2)
    prepare_delivery_history
    edit(@review, "PRAGMA foreign_keys=OFF; UPDATE delivery_receipts SET delivery_attempt_id = 99")
    delivery_review(2)
    edit(@source, "DROP TABLE delivery_receipts")
    delivery_review(2)
    review(0)
  end

  private

  def consent_review(status, explain: true)
    flags = explain ? [ "--explain-updates" ] : []
    compare(status, "--delivery-review", *flags, "--include-suppressions", "--include-consents", @source, @review)
  end

  def prepare_consents
    prepare_deliveries
    prepare_suppressions
    # No address or evidence text columns in the comparison fixtures.
    edit(@source, <<~SQL)
      CREATE TABLE channel_identities (id INTEGER PRIMARY KEY, workspace_id, contact_id REFERENCES contacts(id),
        channel_type, address_digest, address_version, subscribed, created_at, updated_at);
      CREATE TABLE marketing_permissions (id INTEGER PRIMARY KEY, channel_identity_id REFERENCES channel_identities(id),
        address_version, topic, granted_at, recorded_by_id, created_at, updated_at);
      CREATE TABLE tracking_consents (id INTEGER PRIMARY KEY, marketing_permission_id REFERENCES marketing_permissions(id),
        recorded_by_id, revoked_by_id, reference, granted_at, retain_until, revoked_at, created_at, updated_at);
      CREATE TABLE contact_deletions (id INTEGER PRIMARY KEY, workspace_id, contact_id, fingerprint, deleted_at);
      INSERT INTO channel_identities VALUES (1, 1, 1, 'email', 'private-marker', 1, 1, 'a', 'b');
      INSERT INTO marketing_permissions VALUES (1, 1, 1, 'private-marker-topic', 'b', 1, 'a', 'b');
      INSERT INTO tracking_consents VALUES (1, 1, 1, NULL, 'private-marker-reference', 'a', 'c', NULL, 'a', 'b');
      INSERT INTO contact_deletions VALUES (1, 1, 2, 'private-marker-fingerprint', 'b');
    SQL
    FileUtils.copy_file(@source, @review)
  end

  def scope_review(status, source = @source, review = @review)
    compare(status, "--delivery-review", "--include-suppressions", "--compare-scopes", source, review)
  end

  def suppression_details(status)
    compare(status, "--delivery-review", "--explain-updates", "--include-suppressions", @source, @review)
  end

  def suppression_review(status)
    compare(status, "--delivery-review", "--include-suppressions", @source, @review)
  end

  def add_manual_table(path)
    edit(path, <<~SQL)
      CREATE TABLE manual_email_opt_outs (id INTEGER PRIMARY KEY,
        contact_topic_opt_out_id INTEGER REFERENCES contact_topic_opt_outs(id),
        recorded_by_id INTEGER REFERENCES users(id), source, created_at, updated_at);
    SQL
  end

  def prepare_suppressions
    edit(@source, <<~SQL)
      CREATE TABLE contacts (id INTEGER PRIMARY KEY);
      INSERT INTO contacts VALUES (1);
      CREATE TABLE address_suppressions (id INTEGER PRIMARY KEY, workspace_id, channel_type, address_digest,
        reason, created_at, updated_at);
      CREATE TABLE suppressions (id INTEGER PRIMARY KEY, workspace_id, channel_type, address_digest,
        topic, created_at, updated_at);
      CREATE TABLE contact_topic_opt_outs (id INTEGER PRIMARY KEY, workspace_id, contact_id REFERENCES contacts(id),
        channel_type, topic, created_at, updated_at);
      INSERT INTO address_suppressions VALUES (1, 1, 'email', 'private-marker', 'hard_bounce', 'a', 'b');
      INSERT INTO suppressions VALUES (1, 1, 'email', 'private-marker', 'private-marker-topic', 'a', 'b');
      INSERT INTO contact_topic_opt_outs VALUES (1, 1, 1, 'email', 'private-marker-topic', 'a', 'b');
    SQL
    FileUtils.copy_file(@source, @review)
  end

  def update_details(status)
    compare(status, "--delivery-review", "--explain-updates", @source, @review)
  end

  def delivery_review(status)
    compare(status, "--delivery-review", @source, @review)
  end

  def prepare_deliveries
    prepare_review
    prepare_delivery_history
  end

  def prepare_delivery_history
    edit(@source, <<~SQL)
      CREATE TABLE deliveries (id INTEGER PRIMARY KEY, workspace_id, broadcast_id, broadcast_approval_id,
        channel_account_id, contact_id, channel_identity_id, address_version, channel_type, status, suppression_reason,
        marketing, sequence_enrollment_id, sequence_version_id, sequence_step_id, created_at, updated_at);
      CREATE TABLE delivery_attempts (id INTEGER PRIMARY KEY, delivery_id REFERENCES deliveries(id), reference,
        topic_arn, provider_message_id, outcome, started_at, responded_at, rejection_code, retry_of_id, authorized_by_id,
        unsubscribed_at);
      CREATE TABLE delivery_receipts (id INTEGER PRIMARY KEY, delivery_attempt_id REFERENCES delivery_attempts(id),
        notification_id, event, received_at);
      INSERT INTO deliveries (id, marketing, status, sequence_enrollment_id, sequence_version_id, sequence_step_id)
        VALUES (1, 1, 'delivered', 2, 3, 4);
      INSERT INTO delivery_attempts (id, delivery_id, reference, outcome, provider_message_id)
        VALUES (1, 1, 'private-marker', 'unknown', 'private-marker');
      INSERT INTO delivery_receipts VALUES (1, 1, 'private-marker', 'delivered', 'later');
    SQL
    FileUtils.copy_file(@source, @review)
  end

  def review(status)
    compare(status, "--restore-review", @source, @review)
  end

  def prepare_review
    edit(@source, <<~SQL)
      CREATE TABLE sessions (id INTEGER PRIMARY KEY);
      CREATE TABLE broadcasts (id INTEGER PRIMARY KEY, workspace_id, scheduled_at);
      CREATE TABLE broadcast_approvals (id INTEGER PRIMARY KEY, broadcast_id, submitted_by_id, decided_by_id,
        scheduled_by_id, decided_at, intent_digest, status, schedule_state);
      INSERT INTO broadcasts VALUES (4, 1, 'private-marker');
      INSERT INTO broadcast_approvals VALUES (7, 4, 1, 2, 1, 'private-marker', 'private-marker', 'approved', 'scheduled');
    SQL
    FileUtils.copy_file(@source, @review)
  end

  def compare(status, *arguments)
    arguments = [ @source, @review ] if arguments.empty?
    before = files
    out, err, result = Open3.capture3(RbConfig.ruby, COMMAND, *arguments)
    assert_equal status, result.exitstatus
    assert_equal before, files
    refute_match(/private-marker|mcp:write|#{Regexp.escape(@directory)}/, out + err)
    if status == 2
      assert_empty out
      assert_includes err, "Keep dispatch paused"
    else
      assert_empty err
    end
    out
  end

  def files
    Dir.children(@directory).to_h do |entry|
      file = File.join(@directory, entry)
      [ entry, [ File.lstat(file).mtime, Digest::SHA256.file(file).hexdigest ] ]
    end
  end

  def edit(path, sql)
    SQLite3::Database.open(path) { |db| db.execute_batch(sql) }
  end
end
