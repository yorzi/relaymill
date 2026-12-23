# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class WorkspaceInvitationFlowTest < ActionDispatch::IntegrationTest
  setup do
    @prior = ENV.to_h.slice("INVITE_CODES", "REGISTRATION_OPEN", "RELAYMILL_RESTORE_REVIEW")
    %w[INVITE_CODES REGISTRATION_OPEN RELAYMILL_RESTORE_REVIEW].each { |key| ENV.delete(key) }
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "workspace-invite-#{SecureRandom.hex(6)}"
    @password = SecureRandom.hex(16)
    @address = "guest-#{SecureRandom.hex(8)}@example.test"
    TestLogAudit.watch(:invitation, @address, @password)
    @admin = account("admin@example.test")
    @workspace = Workspace.create!(name: "Reading group")
    @membership = @workspace.memberships.create!(user: @admin, role: "admin")
    @list = workspace_invitations_path(@workspace)
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
    %w[INVITE_CODES REGISTRATION_OPEN RELAYMILL_RESTORE_REVIEW].each { |key| ENV[key] = @prior[key] }
  end

  test "a nonoperator admin issues a viewer code once, checks pending invitations and revokes" do
    login(@admin)
    get workspace_members_path(@workspace)
    assert_select "a[href=?]", @list, text: "Invite members"
    get @list
    assert_select "select[name=role] option", count: 2
    assert_select "select[name=role] option[value=admin]", count: 0
    post @list, params: { authenticity_token: csrf, email_address: @address, role: "viewer", approver: "1" }
    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "main textarea[readonly][autocomplete=off]", count: 1
    code = css_select("textarea").sole.text
    assert WorkspaceInvitation::TOKEN_PATTERN.match?(code)
    TestLogAudit.watch(:invitation, code)
    invitation = WorkspaceInvitation.sole
    get @list
    assert_select "h3 bdi", text: @address
    refute response.body.include?(code)
    delete workspace_invitation_path(@workspace, invitation), params: { authenticity_token: csrf }
    assert_response :see_other
    follow_redirect!
    assert_select "[role=status]", text: "Code revoked."
    assert_select "h3", count: 0
    assert invitation.reload.revoked_at
    delete workspace_invitation_path(@workspace, invitation), params: { authenticity_token: csrf }
    assert_response :conflict
    assert_no_difference "Membership.count" do
      post workspace_join_path, params: { authenticity_token: csrf, mode: "existing", invite_code: code }
      assert_response :unprocessable_content
    end
  end

  test "the Chinese workspace entry creates one ordinary account even with general registration closed" do
    row, code = issue
    get new_session_path(locale: "zh-CN")
    assert_select "a[href=?]", new_workspace_join_path(locale: "zh-CN"), text: "使用工作区邀请码加入"
    get new_workspace_join_path(locale: "zh-CN")
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "input[name=mode][value=register]"
    attrs = { mode: "register", invite_code: code, email_address: @address, password: @password, authenticity_token: csrf }
    assert_no_difference "User.count" do
      post registration_path, params: attrs
      assert_response :unprocessable_content
      post workspace_join_path, params: attrs.merge(password: "short")
      assert_response :unprocessable_content
      post workspace_join_path, params: attrs.merge(email_address: "other@example.test")
      assert_response :unprocessable_content
      refute response.body.include?(code)
      refute row.reload.used_at
    end
    assert_difference [ "User.count", "Membership.count" ], 1 do
      post workspace_join_path(locale: "zh-CN"), params: attrs.merge(role: "admin", approver: "1")
      assert_response :see_other
      follow_redirect!
      assert_select "h1", text: @workspace.name
      assert_select "[role=status]", text: /已作为编辑加入/
      assert_select ".home-role", text: /编辑 · 无审批权限/
    end
    assert row.reload.used_at
    assert_not User.find_by!(email_address: @address).instance_operator?
    post workspace_join_path, params: { authenticity_token: csrf, mode: "existing", invite_code: code }
    assert_response :unprocessable_content
    refute response.body.include?(code)
  end

  test "an existing address requires sign in and membership does not switch workspaces" do
    user = account(@address)
    other = Workspace.create!(name: "Current team")
    other.memberships.create!(user: user, role: "viewer")
    row, code = issue
    get new_workspace_join_path
    post workspace_join_path, params: { mode: "register", email_address: @address, invite_code: code,
      password: SecureRandom.hex(16), authenticity_token: csrf }
    assert_response :unprocessable_content
    login(user)
    get new_workspace_join_path
    assert_select "input[name=password]", count: 0
    post workspace_join_path, params: { mode: "register", invite_code: code, authenticity_token: csrf }
    assert_response :conflict
    refute row.reload.used_at
    get new_workspace_join_path
    post workspace_join_path, params: { mode: "existing", invite_code: code, authenticity_token: csrf }
    follow_redirect!
    assert_select "h1", text: other.name
    assert_select "[role=status]", text: /Reading group as Editor/
    assert_select "form[action=?]", select_workspace_path(@workspace)
    assert row.reload.used_at
  end

  test "administration is workspace limited and only a valid request body changes an invitation" do
    other = Workspace.create!(name: "Other")
    other.memberships.create!(user: @admin, role: "admin")
    login(@admin)
    get @list
    attrs = { email_address: @address, role: "viewer", authenticity_token: csrf }
    assert_no_difference "WorkspaceInvitation.count" do
      post workspace_invitations_path(other), params: attrs
      assert_response :not_found
      post @list, params: attrs.except(:authenticity_token)
      assert_response :unprocessable_content
      post @list, params: attrs.merge(role: "admin")
      assert_response :unprocessable_content
      post @list, params: attrs.merge(email_address: [ @address ])
      assert_response :unprocessable_content
      @membership.update!(role: "editor", approver: true)
      get @list
      assert_response :forbidden
      post @list, params: attrs
      assert_response :forbidden
    end
  end

  test "recovery review permits only revocation" do
    row, code = issue
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    get new_workspace_join_path
    assert_select "input[name=invite_code]", count: 0
    post workspace_join_path, params: { mode: "register", invite_code: code,
      email_address: @address, password: @password, authenticity_token: csrf }
    assert_response :unprocessable_content
    login(@admin)
    get @list
    assert_select "input[name=email_address]", count: 0
    auth = csrf
    post @list, params: { email_address: @address, role: "viewer", authenticity_token: auth }
    assert_response :forbidden
    delete workspace_invitation_path(@workspace, row), params: { authenticity_token: auth }
    assert_response :see_other
    assert row.reload.revoked_at
  end

  test "acceptance shares the identity submission budget" do
    row, code = issue
    get new_workspace_join_path
    attrs = { mode: "register", email_address: @address, password: @password, authenticity_token: csrf }
    12.times do
      post workspace_join_path, params: attrs.merge(invite_code: "invalid")
      assert_response :unprocessable_content
    end
    post workspace_join_path, params: attrs.merge(invite_code: code)
    assert_response :too_many_requests
    assert_nil row.reload.used_at
  end

  private

  def issue
    row, code = WorkspaceInvitation.issue!(session_id: @admin.sessions.create!.id, workspace_id: @workspace.id,
      email_address: @address, role: "editor")
    TestLogAudit.watch(:invitation, code)
    [ row, code ]
  end

  def account(address)
    User.create!(email_address: address, password: @password)
  end

  def csrf
    css_select("meta[name=csrf-token]").sole["content"]
  end

  def login(user)
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: @password, authenticity_token: csrf }
    assert_response :redirect
    get root_path
  end
end
