# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"
require_relative "../db/migrate/20261223000100_create_workspace_invitations"

class WorkspaceInvitationTest < ActiveSupport::TestCase
  setup do
    @review = ENV["RELAYMILL_RESTORE_REVIEW"]
    ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
    @workspace = Workspace.create!(name: "Studio")
    @admin = account("issuer@example.test")
    @issuer = @workspace.memberships.create!(user: @admin, role: "admin")
    @session = @admin.sessions.create!
    @email = "guest@example.test"
  end

  teardown { ENV["RELAYMILL_RESTORE_REVIEW"] = @review }

  test "reversing the migration must preserve the invitation history even after revocation" do
    row, = issue
    revoke(row)
    assert_raises(ActiveRecord::IrreversibleMigration) { CreateWorkspaceInvitations.new.down }
    assert row.reload.revoked_at
  end

  test "the issuing response alone carries the code and identifiers are kept out of inspection" do
    freeze_time do
      invitation, token = result = issue(email_address: " GUEST@example.test ")
      assert token.match?(/\Armw_[0-9a-f]{64}\z/)
      assert_equal @workspace.id, invitation.workspace_id
      assert_equal @issuer.id, invitation.issuer_membership_id
      assert_equal 24.hours.from_now, invitation.expires_at
      assert invitation.pending?
      assert_equal invitation, WorkspaceInvitation.pending.sole
      assert_equal @email, invitation.reload.email_address
      assert invitation.token_digest == Digest::SHA256.hexdigest(token)
      refute invitation.email_address_before_type_cast.include?(@email)
      refute invitation.attributes.values.include?(token)
      event = events.sole
      assert_equal "INVITATION_ISSUED", event.code
      assert_equal "raa:actor:User:#{@admin.id}", event.actor_ref
      assert_equal "raa:tenant:Workspace:#{@workspace.id}", event.tenant_ref
      assert_equal invitation.id.to_s, event.record_id
      evidence = [ result.inspect, invitation.full_inspect, event.to_json ].join
      [ token, invitation.token_digest, @email, @admin.email_address ].each { |value| refute evidence.include?(value) }
    end
  end

  test "a code creates one normalized account and one nonapproving member only once" do
    invitation, token = issue(role: "editor")
    member = register(token, email: " Guest@example.test ")
    assert_equal @email, member.user.email_address
    assert_equal @workspace.id, member.workspace_id
    assert_equal "editor", member.role
    refute member.approver?
    refute member.user.instance_operator?
    assert invitation.reload.used_at
    refute invitation.pending?
    assert_empty WorkspaceInvitation.pending
    assert_raises(WorkspaceInvitation::Unavailable) { register(token) }
    session = member.user.sessions.create!
    assert_raises(WorkspaceInvitation::Unavailable) { redeem(token, session) }
    assert_raises(WorkspaceInvitation::Unavailable) { revoke(invitation) }
    assert_equal %w[INVITATION_ISSUED INVITATION_REDEEMED], events.pluck(:code)
    assert_equal "raa:actor:User:#{member.user_id}", events.last.actor_ref
    assert_equal [ invitation.id.to_s ], events.pluck(:record_id).uniq
    refute events.to_json.include?(@email)
  end

  test "a previously taken address requires the matching live session" do
    invitation, token = issue
    account = account(@email)
    ended = account.sessions.create!
    ended.destroy!
    assert_raises(WorkspaceInvitation::Unavailable) { register(token) { flunk } }
    assert_raises(WorkspaceInvitation::Unavailable) { redeem(token, ended) }
    assert_raises(WorkspaceInvitation::Unavailable) { redeem(token, @session) }
    assert_raises(WorkspaceInvitation::Unavailable) { WorkspaceInvitation.redeem!(token: token) }
    assert invitation.reload.pending?
    session = account.sessions.create!
    assert_raises(WorkspaceInvitation::Unavailable) do
      WorkspaceInvitation.redeem!(token: token, session_id: session.id, email_address: @email) { flunk }
    end
    assert_no_difference "User.count" do
      member = redeem(token, session)
      assert_equal account, member.user
      assert_equal "viewer", member.role
      refute member.approver?
    end
  end

  test "a second invitation cannot overwrite an existing role or review grant" do
    user = account(@email)
    session = user.sessions.create!
    member = @workspace.memberships.create!(user: user, role: "viewer", approver: true)
    invitation, token = issue(role: "editor")
    assert_raises(WorkspaceInvitation::Unavailable) { redeem(token, session) }
    assert invitation.reload.pending?
    assert_equal "viewer", member.reload.role
    assert member.approver?
    assert_equal 1, events.count
  end

  test "anonymous redemption checks the code and typed address before registration" do
    invitation, token = issue
    [ nil, "", "rmw_", "rmw_#{SecureRandom.hex(32)}", token.delete_prefix("rmw_") ].each do |invalid|
      assert_raises(WorkspaceInvitation::Unavailable) { register(invalid) { flunk } }
    end
    assert_raises(WorkspaceInvitation::Unavailable) { register(token, email: "other@example.test") { flunk } }
    assert_raises(WorkspaceInvitation::Unavailable) { register(token, email: nil) { flunk } }
    assert_no_difference %w[User.count Membership.count] do
      assert_raises(WorkspaceInvitation::Unavailable) { register(token) { account("other@example.test") } }
      assert_raises(ActiveRecord::RecordInvalid) do
        register(token) { |email| User.create!(email_address: email) }
      end
    end
    assert invitation.reload.pending?
    assert_equal 1, events.count
  end

  test "only an active workspace admin can issue or revoke even when the member is a reviewer" do
    invitation, = issue
    @issuer.update!(role: "editor", approver: true)
    assert_raises(WorkspaceInvitation::Forbidden) { issue }
    assert_raises(WorkspaceInvitation::Forbidden) { revoke(invitation) }
    @issuer.update!(role: "admin")
    @session.destroy!
    assert_raises(WorkspaceInvitation::Forbidden) { issue }
    assert_raises(WorkspaceInvitation::Forbidden) { revoke(invitation) }
    assert invitation.reload.pending?
    assert_equal 1, events.count
  end

  test "the database binds the issuer to the original workspace and membership" do
    invitation, token = issue
    other = Workspace.create!(name: "Other")
    assert_raises(WorkspaceInvitation::Forbidden) { issue(workspace_id: other.id) }
    other.memberships.create!(user: @admin, role: "admin")
    assert_raises(ActiveRecord::RecordNotFound) { revoke(invitation, workspace_id: other.id) }
    assert_raises(ActiveRecord::InvalidForeignKey) do
      WorkspaceInvitation.where(id: invitation.id).update_all(workspace_id: other.id)
    end
    @issuer.update!(role: "viewer")
    assert_raises(WorkspaceInvitation::Unavailable) { register(token) { flunk } }
    @issuer.destroy!
    @workspace.memberships.create!(user: @admin, role: "admin")
    refute WorkspaceInvitation.exists?(invitation.id)
    assert_raises(WorkspaceInvitation::Unavailable) { register(token) { flunk } }
    assert_equal 1, events.count
  end

  test "admin, unsupported roles and malformed email cannot be issued" do
    [ "admin", "approver", "", nil ].each do |role|
      assert_raises(ActiveRecord::RecordInvalid) { issue(role: role) }
    end
    assert_raises(ActiveRecord::RecordInvalid) { issue(email_address: "invalid") }
    assert_empty WorkspaceInvitation.all
    assert_empty events
  end

  test "another admin can revoke before redemption and restore review permits only revocation" do
    invitation, token = issue
    admin = account("another@example.test")
    @workspace.memberships.create!(user: admin, role: "admin")
    session = admin.sessions.create!
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    assert_raises(WorkspaceInvitation::Forbidden) { issue }
    assert_raises(WorkspaceInvitation::Forbidden) { register(token) { flunk } }
    assert revoke(invitation, session_id: session.id).revoked_at
    ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
    assert_raises(WorkspaceInvitation::Unavailable) { register(token) { flunk } }
    assert_raises(WorkspaceInvitation::Unavailable) { revoke(invitation) }
    assert_empty WorkspaceInvitation.pending
    assert_equal %w[INVITATION_ISSUED INVITATION_REVOKED], events.pluck(:code)
    assert_equal "raa:actor:User:#{admin.id}", events.last.actor_ref
    refute events.to_json.include?(@email)
  end

  test "expiry is exclusive even if registration started in time" do
    invitation, token = issue
    travel_to invitation.expires_at, with_usec: true do
      assert_empty WorkspaceInvitation.pending
      assert_raises(WorkspaceInvitation::Unavailable) { register(token) { flunk } }
    end
    assert_no_difference %w[User.count Membership.count] do
      assert_raises(WorkspaceInvitation::Unavailable) do
        register(token) do |email|
          travel_to invitation.expires_at + 1.second
          account(email)
        end
      end
    end
    assert_nil invitation.reload.used_at
    assert_equal 1, events.count
  end

  test "failed audit writes roll back issue, registration, membership, use and revocation" do
    invitation, token = issue
    ApplicationRecord.with_connection do |db|
      db.execute(<<~SQL)
        CREATE TEMP TRIGGER fail_invitation_audit BEFORE INSERT ON rails_ai_admin_audit_events
        WHEN NEW.resource_key = 'workspace_invitations'
        BEGIN SELECT RAISE(ABORT, 'audit unavailable'); END
      SQL
      begin
        assert_no_difference %w[User.count Membership.count WorkspaceInvitation.count] do
          assert_raises(ActiveRecord::StatementInvalid) { issue }
          assert_raises(ActiveRecord::StatementInvalid) { register(token) }
          assert_raises(ActiveRecord::StatementInvalid) { revoke(invitation) }
        end
      ensure
        db.execute("DROP TRIGGER fail_invitation_audit")
      end
    end
    assert invitation.reload.pending?
    assert_equal 1, events.count
  end

  private

  def account(email)
    User.create!(email_address: email, password: SecureRandom.hex(16))
  end

  def issue(email_address: @email, role: "viewer", workspace_id: @workspace.id)
    WorkspaceInvitation.issue!(session_id: @session.id, workspace_id: workspace_id, email_address: email_address, role: role)
  end

  def revoke(invitation, session_id: @session.id, workspace_id: @workspace.id)
    WorkspaceInvitation.revoke!(session_id: session_id, workspace_id: workspace_id, invitation_id: invitation.id.to_s)
  end

  def register(token, email: @email, &block)
    WorkspaceInvitation.redeem!(token: token, email_address: email, &(block || method(:account)))
  end

  def redeem(token, session)
    WorkspaceInvitation.redeem!(token: token, session_id: session.id)
  end

  def events
    RailsAiAdmin::AuditEvent.where(resource_key: "workspace_invitations").order(:id)
  end
end
