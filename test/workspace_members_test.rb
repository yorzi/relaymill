require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class WorkspaceMembersTest < ActionDispatch::IntegrationTest
  setup do
    @review = ENV["RELAYMILL_RESTORE_REVIEW"]
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "member-check-#{SecureRandom.hex(6)}"
    @password = SecureRandom.hex(18)
    @member_password = SecureRandom.hex(18)
    TestLogAudit.watch(:member_password, @password, @member_password)
    @operator = InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "operator@example.test",
      password: @password, workspace_name: "Example team")
    @own = @operator.memberships.sole
    @workspace = @own.workspace
    @peer = User.create!(email_address: "editor@example.test", password: @member_password)
    @member = @workspace.memberships.create!(user: @peer, role: "editor")
    @path = workspace_members_path(@workspace)
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
    ENV["RELAYMILL_RESTORE_REVIEW"] = @review
  end

  test "the operator confirms a change for a named person in one workspace" do
    sign_in
    get root_path
    assert_select 'a[href=?]', @path, text: "Members and approvers"
    get workspace_reviews_path(@workspace)
    assert_select 'a[href=?]', @path
    get @path
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "main section", count: 2
    assert_select "#member-#{@member.id} details" do
      assert_select "summary", text: "Grant approval rights"
      assert_select "form[action=?]", workspace_member_path(@workspace, @member)
      assert_select "input[type=password][required][autocomplete=current-password]"
      assert_select "input[name=expected][value='0']"
      assert_select "input[name=grant][value='1']"
      assert_select "p", text: /editor@example.test.*Example team/
    end
    assert_difference "RailsAiAdmin::AuditEvent.count", 1 do
      change
      assert_redirected_to workspace_members_path(@workspace, anchor: "member-#{@member.id}")
      follow_redirect!
      assert_select "main [role=status]", text: "Approval rights granted."
      assert_select "#member-#{@member.id} summary", text: "Remove approval rights"
    end
    assert @member.reload.approver?
    assert_equal "editor", @member.role
    refute @own.reload.approver?
    assert_no_difference "RailsAiAdmin::AuditEvent.count" do
      change
      assert_response :conflict
      assert_select "[role=alert]", text: /Check the current status/
    end
    refute_includes response.body, @password
    change(expected: "1", grant: "0")
    assert_response :see_other
    refute @member.reload.approver?
    assert_equal %w[REVIEW_GRANTED REVIEW_REVOKED], events.pluck(:code)
  end

  test "the operator can grant themselves separately and only remove access on a recovery copy" do
    @operator.update!(locale: "zh-CN")
    sign_in
    get @path
    assert_select "h1", text: "成员与审批人"
    assert_select "#member-#{@own.id} summary", text: /授予审批权/
    change(@own)
    assert_response :see_other
    assert @own.reload.approver?
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    get @path
    assert_select "#member-#{@own.id} summary", text: /撤销审批权/
    assert_select "#member-#{@member.id} form", count: 0
    change
    assert_response :forbidden
    refute @member.reload.approver?
    change(@own, expected: "1", grant: "0")
    assert_response :see_other
    refute @own.reload.approver?
  end

  test "a workspace administrator can inspect members but cannot grant even their own approval right" do
    @member.update!(role: "admin")
    sign_in(@peer, @member_password)
    get @path
    assert_response :success
    assert_select "main section", count: 2
    assert_select "main section form", count: 0
    change(password: @member_password)
    assert_response :forbidden
    refute @member.reload.approver?
    assert_empty events
    @member.update!(role: "viewer", approver: true)
    get @path
    assert_response :forbidden
    get root_path
    assert_select 'a[href=?]', @path, count: 0
    change(@own, password: @member_password)
    assert_response :forbidden
  end

  test "a new password is required on every submission and only the selected workspace may change" do
    other = Workspace.create!(name: "Other team")
    foreign = other.memberships.create!(user: @peer, role: "viewer")
    other.memberships.create!(user: @operator, role: "admin")
    sign_in
    get workspace_members_path(other)
    assert_response :not_found
    change(foreign)
    assert_response :not_found
    change(password: @member_password)
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /Check your current password/
    assert_select "#member-#{@member.id} details[open] input[autofocus][aria-invalid=true]"
    assert_select "details[open]", count: 1
    assert_select "input[type=password][value]", count: 0
    refute_includes response.body, @member_password
    patch workspace_member_path(@workspace, @member, grant: "1"), params: { authenticity_token: @token, expected: "0", password: @password }
    assert_response :conflict
    patch workspace_member_path(@workspace, @member), params: { expected: "0", grant: "1", password: @password }
    assert_response :unprocessable_content
    refute @member.reload.approver?
    refute foreign.reload.approver?
    assert_empty events
  end

  test "repeated confirmation failures share the identity submission budget" do
    sign_in
    11.times do
      change(password: @member_password)
      assert_response :unprocessable_content
    end
    change
    assert_response :too_many_requests
    refute @member.reload.approver?
    assert_empty events
  end

  test "the last page retains the original member after confirmation" do
    25.times do |index|
      user = User.create!(email_address: "example-#{index}@example.test", password: SecureRandom.hex(18))
      @workspace.memberships.create!(user: user, role: "viewer")
    end
    sign_in
    get @path
    assert_select "main section", count: 25
    get css_select("main nav a").sole["href"]
    assert_select "main section", count: 2
    target = css_select("#member-#{@member.id} form").sole["action"]
    patch target, params: { authenticity_token: @token, expected: "0", grant: "1", password: @password }
    follow_redirect!
    assert_select "#member-#{@member.id} summary", text: "Remove approval rights"
    get @path, params: { before: "no" }
    assert_response :bad_request
  end

  private

  def events
    RailsAiAdmin::AuditEvent.where(resource_key: "memberships").order(:id)
  end

  def sign_in(user = @operator, password = @password)
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: password,
      authenticity_token: css_select("meta[name=csrf-token]").sole["content"] }
    assert_response :redirect
    get root_path
    @token = css_select("meta[name=csrf-token]").sole["content"]
  end

  def change(member = @member, expected: "0", grant: "1", password: @password)
    patch workspace_member_path(@workspace, member), params: { expected: expected, grant: grant,
      password: password, authenticity_token: @token }
  end
end
