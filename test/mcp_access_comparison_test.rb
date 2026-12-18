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

  private

  def compare(status, source = @source, review = @review)
    before = files
    out, err, result = Open3.capture3(RbConfig.ruby, COMMAND, source, review)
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
