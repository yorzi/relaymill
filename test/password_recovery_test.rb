require_relative "../config/environment"
require "rails/test_help"
require_relative "support/local_smtp"

class PasswordRecoveryTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  def queue_adapter_for_test
    ActiveJob::QueueAdapters::TestAdapter.new
  end

  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "recovery-#{SecureRandom.hex(8)}"
    @prior_pause = ENV.delete("RELAYMILL_PAUSE_DISPATCH")
    @config = { enabled: true, host: "smtp.example.test", port: 587, ipv4: "93.184.216.34",
      username: SecureRandom.hex(12), password: SecureRandom.hex(20), from_address: "recovery@example.test" }
    @prior_config = Rails.application.config.x.password_recovery
    Rails.application.config.x.password_recovery = @config
    @user = User.create!(email_address: "member@example.test", password: SecureRandom.hex(18))
    @replacement = SecureRandom.hex(18)
  end

  teardown do
    @user&.destroy!
    @workspace&.destroy!
    Rails.application.config.x.password_recovery = @prior_config
    ENV["RELAYMILL_PAUSE_DISPATCH"] = @prior_pause
    Rack::Attack.cache.prefix = @prefix
  end

  test "an instance sender is required and dispatch pause hides recovery" do
    [ {}, @config.merge(enabled: false), @config.except(:password) ].each do |config|
      Rails.application.config.x.password_recovery = config
      get new_session_path
      assert_select "a[href=?]", new_password_path, count: 0
      post password_path, params: { email_address: @user.email_address, authenticity_token: csrf }
      assert_response :not_found
    end
    Rails.application.config.x.password_recovery = @config
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    get new_password_path
    assert_response :not_found
    get edit_password_path
    assert_response :not_found
    assert_no_enqueued_jobs
  end

  test "Chinese reset keeps the chosen page language separate from the account language" do
    get new_session_path(locale: "zh-CN")
    assert_select "a[href=?]", new_password_path(locale: "zh-CN"), text: "忘记密码？"
    get new_password_path(locale: "zh-CN")
    assert_select "a[href=?]", edit_password_path(locale: "zh-CN")
    assert_no_enqueued_jobs do
      post password_path(locale: "zh-CN"), params: { email_address: "unknown@example.test", authenticity_token: csrf }
    end
    assert_redirected_to edit_password_path(locale: "zh-CN")
    follow_redirect!
    assert_select "html[lang=zh-CN] h1", text: "设置新密码"
    assert_select "a[hreflang=en][href=?]", edit_password_path(locale: "en")
    patch password_path(locale: "zh-CN"), params: { password: @replacement, token: "bad", authenticity_token: csrf }
    assert_select "[role=alert]", text: /两次输入/
    patch password_path(locale: "zh-CN"), params: { password: @replacement, password_confirmation: @replacement,
      token: "bad", authenticity_token: csrf }
    assert_select "[role=alert]", text: /已过期/
    assert_select "a[href=?]", new_password_path(locale: "zh-CN"), text: "重新申请重置码"
    assert_equal "en", @user.reload.locale
  end

  test "request and confirmation are independent of registration and never grant membership" do
    get new_session_path
    assert_select "a[href=?]", new_password_path
    assert_no_enqueued_jobs { request_code("unknown@example.test") }
    assert_enqueued_jobs(1, only: PasswordRecoveryJob) { request_code(" MEMBER@example.test ") }
    arguments = enqueued_jobs.sole.fetch(:args)
    assert_equal [ @user.id, @user.updated_at.utc.iso8601(6) ], arguments.first(2)
    assert_equal 3, arguments.size
    assert_kind_of Integer, arguments.last
    2.times { @user.sessions.create! }
    code = receive_code
    assert_equal @user, User.find_by_password_reset_token(code)
    assert_no_difference([ "User.count", "Membership.count", "Workspace.count" ]) do
      change(code, password: "short")
      assert_response :unprocessable_content
      change(code, confirmation: "different")
      assert_response :unprocessable_content
      refute response.body.include?(code)
      assert_equal 2, @user.sessions.count
      change(code)
      assert_redirected_to new_session_path
      assert_empty @user.sessions.reload
      assert @user.reload.authenticate(@replacement)
      assert_nil User.find_by_password_reset_token(code)
      get root_path
      assert_redirected_to new_session_path
      change(code, password: SecureRandom.hex(18))
      assert_response :unprocessable_content
      assert @user.reload.authenticate(@replacement)
      get new_session_path
      post session_path, params: { email_address: @user.email_address, password: @replacement, authenticity_token: csrf }
      assert_redirected_to root_path
      assert_empty @user.memberships
      refute @user.instance_operator?
    end
  end

  test "the Chinese code expires without ending an existing login" do
    @user.update!(locale: "zh-CN")
    @user.sessions.create!
    request_code(@user.email_address)
    code = receive_code
    assert_equal @user, User.find_by_password_reset_token(code)
    travel 16.minutes do
      change(code)
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: /invalid or has expired/
      assert_equal 1, @user.sessions.count
      refute @user.reload.authenticate(@replacement)
    end
  end

  test "reset preserves the original workspace role and signs out only the account being recovered" do
    @workspace = Workspace.create!(name: "Original workspace")
    membership = @workspace.memberships.create!(user: @user, role: "viewer")
    other = User.create!(email_address: "other@example.test", password: SecureRandom.hex(18))
    other_login = other.sessions.create!
    @user.sessions.create!
    request_code(@user.email_address)
    code = receive_code
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    get new_session_path
    patch password_path, params: { token: code, password: @replacement, password_confirmation: @replacement, authenticity_token: csrf }
    assert_response :not_found
    assert_equal 1, @user.sessions.count
    ENV.delete("RELAYMILL_PAUSE_DISPATCH")
    change(code)
    assert_redirected_to new_session_path
    assert_equal [ [ membership.id, @workspace.id, "viewer" ] ], @user.memberships.pluck(:id, :workspace_id, :role)
    assert_empty @user.sessions.reload
    assert_equal [ other_login ], other.sessions.reload.to_a
  ensure
    other&.destroy!
  end

  test "queued requests stop after a pause, account change or delay" do
    request_code(@user.email_address)
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    perform_enqueued_jobs
    ENV.delete("RELAYMILL_PAUSE_DISPATCH")
    request_code(@user.email_address)
    @user.update!(password: @replacement)
    perform_enqueued_jobs
    request_code(@user.email_address)
    travel(16.minutes) { perform_enqueued_jobs }
    assert_empty enqueued_jobs
  end

  test "an uncertain response never queues a second message" do
    request_code(@user.email_address)
    server = LocalSmtp.new(@config, reply: :drop).run { perform_enqueued_jobs }
    assert_equal 1, server.connections
    assert_no_enqueued_jobs
  end

  test "recovery actions count toward the identity submission limit" do
    travel_to Time.current.change(sec: 58)
    12.times { request_code("unknown@example.test") }
    change("invalid")
    assert_response :too_many_requests
    assert_equal "2", response.headers["Retry-After"]
    assert_no_enqueued_jobs
  end

  private

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def request_code(email)
    get new_password_path
    assert_response :success
    post password_path, params: { email_address: email, authenticity_token: csrf }
    assert_redirected_to edit_password_path
    follow_redirect!
    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "p", text: /If the email matches/
    refute response.body.include?(@user.email_address)
  end

  def receive_code
    server = LocalSmtp.new(@config).run { perform_enqueued_jobs }
    assert_equal 1, server.connections
    assert server.authenticated
    assert_equal "<#{@user.email_address}>", server.recipient
    assert_equal "<#{@config[:from_address]}>", server.sender
    mail = Mail.read_from_string(server.message)
    assert_equal(@user.locale == "zh-CN" ? "重置 RelayMill 密码" : "Reset your RelayMill password", mail.subject)
    body = mail.body.decoded
    refute body.include?("http")
    body.lines.last.strip
  end

  def change(code, password: @replacement, confirmation: password)
    get edit_password_path
    patch password_path, params: { token: code, password: password, password_confirmation: confirmation, authenticity_token: csrf }
  end
end
