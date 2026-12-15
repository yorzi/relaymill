require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class SesChannelTest < ActionDispatch::IntegrationTest
  setup do
    password = SecureRandom.hex(18)
    user = User.create!(email_address: "admin@example.test", password: password)
    @workspace = Workspace.create!(name: "One")
    @membership = @workspace.memberships.create!(user: user, role: "admin")
    @other = Workspace.create!(name: "Two")
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: password, authenticity_token: token }
    get workspace_ses_channel_path(@workspace)
    assert_response :success
    @csrf = token
    @keys = { access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20) }
    TestLogAudit.watch(:ses_credentials, *@keys.values)
  end

  test "creates an encrypted account and rotates the credential pair atomically" do
    save(@workspace, @keys)
    assert_response :redirect
    follow_redirect!
    account = @workspace.channel_accounts.sole
    assert_select "#marketing-check", count: 0
    assert_equal @keys.stringify_keys, account.credentials
    assert account.encrypted_attribute?(:credentials)
    @keys.each_value do |value|
      refute_includes account.ciphertext_for(:credentials), value
      refute_includes response.body, value
    end
    save(@workspace, { from_address: "updated@example.test" })
    assert_equal @keys.stringify_keys, account.reload.credentials
    save(@workspace, { access_key_id: "partial", region: "eu-west-1" })
    assert_response :unprocessable_content
    assert_equal "us-east-1", account.reload.region
    assert_equal @keys.stringify_keys, account.credentials
    new_keys = { access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20) }
    save(@workspace, new_keys)
    assert_equal new_keys.stringify_keys, account.reload.credentials
  end

  test "a paused channel hides the test action and declines a stale submission" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    save(@workspace, @keys)
    follow_redirect!
    assert_select "button", text: "Send test email to me"
    revision = css_select("form[action$='/test_email'] input[name=channel_revision]").sole["value"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    post test_email_workspace_ses_channel_path(@workspace), params: { authenticity_token: @csrf, channel_revision: revision }
    assert_redirected_to workspace_ses_channel_path(@workspace)
    follow_redirect!
    assert_select "[role=status]", text: /No test email was sent/
    assert_select "button", text: "Send test email to me", count: 0
    assert_select "p", text: /Test emails are unavailable/
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "missing revision and a replaced credential pair require a fresh review in Chinese" do
    @membership.user.update!(locale: "zh-CN")
    save(@workspace, @keys)
    follow_redirect!
    assert_select "html[lang='zh-CN'] h1", text: "邮件通道"
    assert_select "[role=status]", text: "已保存邮件通道。"
    revision = css_select("form[action$='/test_email'] input[name=channel_revision]").sole["value"]
    save(@workspace, { access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20) })
    [ nil, revision ].each do |version|
      post test_email_workspace_ses_channel_path(@workspace),
        params: { authenticity_token: @csrf, channel_revision: version }.compact
      assert_response :conflict
      assert_select "[role=alert]", text: /未向供应商发出请求/
      assert_select "input[type=password][value]", count: 0
    end
  end

  test "rejects invalid settings, stale workspace and demoted membership" do
    save(@workspace, @keys.merge(region: "unknown"))
    assert_response :unprocessable_content
    save(@workspace, @keys.merge(from_address: "invalid"))
    assert_response :unprocessable_content
    save(@other, @keys)
    assert_response :not_found
    post test_email_workspace_ses_channel_path(@other), params: { authenticity_token: @csrf }
    assert_response :not_found
    post account_status_workspace_ses_channel_path(@other), params: { authenticity_token: @csrf }
    assert_response :not_found
    @membership.update!(role: "editor")
    get workspace_ses_channel_path(@workspace)
    assert_response :forbidden
    save(@workspace, @keys)
    assert_response :forbidden
    post test_email_workspace_ses_channel_path(@workspace), params: { authenticity_token: @csrf }
    assert_response :forbidden
    post account_status_workspace_ses_channel_path(@workspace), params: { authenticity_token: @csrf }
    assert_response :forbidden
    assert_empty ChannelAccount.all
  end

  private

  def token
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def save(workspace, attributes)
    channel = { region: "us-east-1", from_address: "sender@example.test" }.merge(attributes)
    patch workspace_ses_channel_path(workspace), params: { channel: channel, authenticity_token: @csrf }
  end
end
