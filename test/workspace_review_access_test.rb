# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"

class WorkspaceReviewAccessTest < ActiveSupport::TestCase
  setup do
    @review = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
    @password = SecureRandom.hex(36)
    @operator = InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "operator@example.test",
      password: @password, workspace_name: "First")
    @session = @operator.sessions.create!
    @own = @operator.memberships.sole
    @workspace = @own.workspace
    @user = User.create!(email_address: "member@example.test", password: SecureRandom.hex(16))
    @member = @workspace.memberships.create!(user: @user, role: "viewer")
  end

  teardown { ENV["RELAYMILL_RESTORE_REVIEW"] = @review }

  test "the first operator must explicitly grant and remove their own workspace authority" do
    assert_equal "admin", @own.role
    refute @own.approver?
    assert change(membership_id: @own.id.to_s).approver?
    refute change(membership_id: @own.id, expected: true, grant: false).approver?
    refute @own.reload.approver?
    assert_equal "admin", @own.role
    refute @member.reload.approver?
    assert_equal %w[REVIEW_GRANTED REVIEW_REVOKED], events.pluck(:code)
    assert_equal [ @own.id.to_s ], events.pluck(:record_id).uniq
  end

  test "only review authority changes and each decision has a private audit receipt" do
    before = @member.attributes.except("approver", "updated_at")
    assert_equal @member, change
    assert @member.reload.approver?
    refute @member.can_retry_delivery?
    assert_equal before, @member.attributes.except("approver", "updated_at")
    refute @own.reload.approver?
    event = events.sole
    assert_equal "raa:actor:User:#{@operator.id}", event.actor_ref
    assert_equal "raa:tenant:Workspace:#{@workspace.id}", event.tenant_ref
    assert_equal @member.id.to_s, event.record_id
    assert_equal %w[update succeeded ui REVIEW_GRANTED], [ event.operation, event.status, event.origin, event.code ]
    assert_equal [ "approver" ], event.changed_fields
    assert_predicate event, :readonly?
    assert_predicate event.created_at, :present?
    change(expected: true, grant: false)
    assert_equal 2, events.pluck(:correlation_ref).uniq.size
    assert_equal "REVIEW_REVOKED", events.last.code
    evidence = events.to_json
    refute evidence.include?(@password)
    refute evidence.include?(@operator.password_digest)
    refute evidence.include?("@example.test")
  end

  test "an administrator and reviewer cannot delegate or remove review authority" do
    @member.update!(role: "admin", approver: true)
    session = @user.sessions.create!
    assert_no_difference "RailsAiAdmin::AuditEvent.count" do
      assert_raises(WorkspaceReviewAccess::Forbidden) do
        change(session_id: session.id, password: @user.password, membership_id: @own.id)
      end
      assert_raises(WorkspaceReviewAccess::Forbidden) do
        change(session_id: session.id, password: @user.password, expected: true, grant: false)
      end
    end
    refute @own.reload.approver?
    assert @member.reload.approver?
  end

  test "operators must belong to the selected workspace and cannot target a different membership" do
    other = Workspace.create!(name: "Second")
    target = other.memberships.create!(user: @user, role: "editor")
    assert_raises(WorkspaceReviewAccess::Forbidden) { change(workspace_id: other.id, membership_id: target.id) }
    other.memberships.create!(user: @operator, role: "viewer")
    assert_raises(ActiveRecord::RecordNotFound) { change(membership_id: target.id) }
    assert_raises(ActiveRecord::RecordNotFound) { change(workspace_id: other.id) }
    assert_empty events
    assert change(workspace_id: other.id.to_s, membership_id: target.id).approver?
    assert_equal "raa:tenant:Workspace:#{other.id}", events.sole.tenant_ref
    refute @member.reload.approver?
    assert target.reload.approver?
  end

  test "a replaced member never inherits an old form and identifiers are exact" do
    @member.destroy!
    replacement = @workspace.memberships.create!(user: @user, role: "admin")
    assert_raises(ActiveRecord::RecordNotFound) { change }
    assert_raises(ActiveRecord::RecordNotFound) { change(membership_id: "#{replacement.id}x") }
    assert_raises(ActiveRecord::RecordNotFound) { change(membership_id: [ replacement.id ]) }
    assert_raises(WorkspaceReviewAccess::Forbidden) { change(session_id: nil, membership_id: replacement.id) }
    assert_raises(WorkspaceReviewAccess::Forbidden) { change(workspace_id: [ @workspace.id ], membership_id: replacement.id) }
    refute replacement.reload.approver?
    assert_empty events
  end

  test "every change needs the current password and a live session" do
    [ nil, "", @user.password, "#{@password}x" ].each do |password|
      assert_raises(WorkspaceReviewAccess::VerificationFailed) { change(password: password) }
    end
    assert_empty events
    change
    assert_raises(WorkspaceReviewAccess::VerificationFailed) { change(password: "", expected: true, grant: false) }
    @session.destroy!
    assert_raises(WorkspaceReviewAccess::Forbidden) { change(expected: true, grant: false) }
    assert @member.reload.approver?
    assert_equal 1, events.count
  end

  test "a session removed after the operator was loaded cannot authorize a change" do
    interrupt_verification(WorkspaceReviewAccess::Forbidden) { @session.delete }
  end

  test "a changed password invalidates a previously loaded verifier even with a live session" do
    interrupt_verification(WorkspaceReviewAccess::VerificationFailed) do
      @operator.update!(password: SecureRandom.hex(16))
    end
    assert Session.exists?(@session.id)
  end

  test "nonboolean, unchanged and stale requests cannot override the current decision" do
    [ [ nil, true ], [ false, "1" ], [ "0", true ], [ false, false ], [ true, true ], [ true, false ] ].each do |expected, grant|
      assert_raises(WorkspaceReviewAccess::Conflict) { change(expected: expected, grant: grant) }
    end
    assert_empty events
    change
    assert_raises(WorkspaceReviewAccess::Conflict) { change }
    assert @member.reload.approver?
    assert_equal 1, events.count
  end

  test "restore review permits verified withdrawal but no new grant" do
    @member.update!(approver: true)
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    assert_raises(WorkspaceReviewAccess::Forbidden) { change(membership_id: @own.id) }
    assert_raises(WorkspaceReviewAccess::VerificationFailed) { change(expected: true, grant: false, password: "") }
    refute change(expected: true, grant: false).approver?
    assert_raises(WorkspaceReviewAccess::Forbidden) { change }
    refute @own.reload.approver?
    refute @member.reload.approver?
    assert_equal "REVIEW_REVOKED", events.sole.code
  end

  test "an audit insert failure rolls back the change even within a larger transaction" do
    ApplicationRecord.with_connection do |db|
      db.execute(<<~SQL)
        CREATE TEMP TRIGGER fail_review_audit BEFORE INSERT ON rails_ai_admin_audit_events
        WHEN NEW.resource_key = 'memberships'
        BEGIN SELECT RAISE(ABORT, 'audit unavailable'); END
      SQL
      begin
        error = assert_raises(ActiveRecord::StatementInvalid) { change }
        assert_match(/audit unavailable/, error.message)
      ensure
        db.execute("DROP TRIGGER fail_review_audit")
      end
    end
    refute @member.reload.approver?
    assert_empty events
  end

  private

  # Make the first operator lookup stale without a thread, a sleep or a
  # separate database. The writer must read the session and user again.
  def interrupt_verification(error)
    fired = false
    interrupt = lambda do |event|
      next if fired || event.payload[:class_name] != "User"

      fired = true
      yield
    end
    ActiveSupport::Notifications.subscribed(interrupt, "instantiation.active_record") do
      assert_raises(error) { change }
    end
    assert fired
    refute @member.reload.approver?
    assert_empty events
  end

  def change(**options)
    WorkspaceReviewAccess.change!(session_id: @session.id, workspace_id: @workspace.id,
      membership_id: @member.id, password: @password, expected: false, grant: true, **options)
  end

  def events
    RailsAiAdmin::AuditEvent.where(resource_key: "memberships").order(:id)
  end
end
