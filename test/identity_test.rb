require_relative "../config/environment"
require "rails/test_help"

class IdentityTest < ActionDispatch::IntegrationTest
  setup do
    @password = SecureRandom.hex(18)
    @invite = SecureRandom.hex(16)
    @prior_gate = ENV.to_h.slice("REGISTRATION_OPEN", "INVITE_CODES")
    ENV.delete("REGISTRATION_OPEN")
    ENV.delete("INVITE_CODES")
    @cache_prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "identity-check-#{SecureRandom.hex(6)}"
  end

  teardown do
    Rack::Attack.cache.prefix = @cache_prefix
    %w[REGISTRATION_OPEN INVITE_CODES].each { |key| ENV[key] = @prior_gate[key] }
  end

  test "a language preference requires a signed in user" do
    user = User.create!(email_address: "operator@example.test", password: @password)
    get new_session_path
    patch account_language_path, params: { locale: "zh-CN", authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    assert_redirected_to new_session_path
    assert_equal "en", user.reload.locale
  end

  test "local bootstrap credential creates one operator atomically and then stays closed" do
    token = InstanceBootstrap.issue!
    credentials = { email_address: "owner@example.test", password: @password, workspace_name: "First" }
    submit "/bootstrap", params: credentials.merge(token: "invalid")
    assert_response :not_found
    assert_no_difference("User.count") do
      submit "/bootstrap", params: credentials.merge(token: token, workspace_name: "")
      assert_response :unprocessable_content
    end
    submit "/bootstrap", params: credentials.merge(token: token)
    assert_redirected_to "/"
    assert User.sole.instance_operator?
    assert_equal "admin", Membership.sole.role
    get "/admin"
    assert_response :success
    submit "/bootstrap", params: credentials.merge(token: token, email_address: "later@example.test")
    assert_response :not_found
    assert_equal 1, Workspace.count
    assert_raises(InstanceBootstrap::Unavailable) { InstanceBootstrap.issue! }
    get "/bootstrap/new"
    assert_response :not_found
  end

  test "expired and rotated bootstrap credentials cannot be claimed" do
    old = InstanceBootstrap.issue!
    token = InstanceBootstrap.issue!
    attrs = { email_address: "wrong@example.test", password: @password, workspace_name: "First" }
    assert_raises(InstanceBootstrap::Unavailable) { InstanceBootstrap.claim!(token: old, **attrs) }
    travel 16.minutes do
      assert_raises(InstanceBootstrap::Unavailable) { InstanceBootstrap.claim!(token: token, **attrs) }
    end
    assert_empty User.all
  end

  test "ordinary registration is gated independently of login and bootstrap" do
    workspace = Workspace.create!(name: "Private")
    attrs = { email_address: " MEMBER@example.test ", password: @password, role: "admin", workspace_id: workspace.id }
    get "/"
    assert_redirected_to "/session/new"
    submit "/registration", params: attrs
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: "A valid invitation is required."
    ENV["INVITE_CODES"] = @invite
    submit "/registration", params: attrs.merge(invite_code: "wrong")
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: "A valid invitation is required."
    assert_empty User.all
    submit "/registration", params: attrs.merge(invite_code: @invite)
    assert_redirected_to "/"
    assert_equal "member@example.test", User.sole.email_address
    assert_empty User.sole.memberships
    refute User.sole.instance_operator?
    get "/admin"
    assert_response :not_found
    submit "/workspaces/#{workspace.id}/select"
    assert_response :not_found
    submit "/workspaces", params: { name: "Member's new workspace" }
    assert_redirected_to "/"
    assert_equal "admin", User.sole.memberships.sole.role
    refute User.sole.instance_operator?
    delete "/session", headers: csrf_headers
    assert_empty Session.all
    ENV.delete("INVITE_CODES")
    submit "/session", params: attrs
    assert_redirected_to "/"
    assert_equal 1, Session.count
    get "/admin"
    assert_response :success
    Membership.sole.update!(role: "viewer")
    get "/admin"
    assert_response :not_found
  end

  test "open registration creates an ordinary account and limits repeated submissions" do
    ENV["REGISTRATION_OPEN"] = "true"
    submit "/registration", params: { email_address: "member@example.test", password: @password }
    assert_redirected_to "/"
    assert_empty Membership.all
    refute User.sole.instance_operator?
    11.times { submit "/session", params: { email_address: "none@example.test", password: "invalid" } }
    assert_response :unprocessable_content
    submit "/registration", params: { email_address: "other@example.test", password: @password }
    assert_response :too_many_requests
    assert_equal 1, User.count
  end
  private

  def submit(path, params: {})
    post path, params: params, headers: csrf_headers
  end

  def csrf_headers
    get "/session/new"
    { "X-CSRF-Token" => css_select('meta[name="csrf-token"]').first["content"] }
  end
end
