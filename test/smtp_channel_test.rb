require_relative "../config/environment"
require "rails/test_help"

class SmtpChannelTest < ActionDispatch::IntegrationTest
  setup do
    password = SecureRandom.hex(18)
    user = User.create!(email_address: "smtp-admin@example.test", password: password)
    @workspace = Workspace.create!(name: "Studio")
    @membership = @workspace.memberships.create!(user: user, role: "admin")
    @other = Workspace.create!(name: "Elsewhere")
    @config = { enabled: true, host: "smtp.example.test", port: 587, ipv4: "93.184.216.34",
      username: SecureRandom.hex(12), password: SecureRandom.hex(20),
      from_address: "notes@example.test", reply_to: "desk@example.test" }
    Rails.application.config.x.smtp_channels = { "workspace_#{@workspace.id}": @config }
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: password, authenticity_token: token }
    get workspace_ses_channel_path(@workspace)
    @csrf = token
  end

  teardown do
    Rails.application.config.x.smtp_channels = {}
  end

  test "email channel shortcuts match the installed sections in both languages" do
    { "en" => "Jump to sender", "zh-CN" => "跳到发件通道" }.each do |locale, label|
      @membership.user.update!(locale: locale)
      get workspace_ses_channel_path(@workspace)
      assert_response :ok
      links = css_select("nav.settings-links[aria-label='#{label}'] a")
      assert_equal %w[SES SMTP], links.map(&:text)
      assert_equal %w[#ses #smtp], links.map { |link| link["href"] }
      links.each { |link| assert_select "#{link["href"]}[tabindex='-1']", count: 1 }
    end
  end

  test "admin activates only the provisioned identity without copying connection secrets or changing SES" do
    assert_select "#smtp button", text: "Activate SMTP sender"
    assert_select "#smtp input[name=password]", count: 0
    ses = @workspace.configure_ses!(region: "us-east-1", from_address: @config[:from_address],
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    activate(from_address: "other@example.test")
    assert_response :conflict
    activate(reply_to: "other@example.test")
    assert_response :conflict
    assert_equal [ ses ], @workspace.channel_accounts.to_a
    activate(host: "different.example.test", username: "other")
    follow_redirect!
    assert_select "#smtp button", text: "Send SMTP test to me"
    account = @workspace.channel_accounts.find_by!(provider: "smtp")
    assert_equal [ "binding" ], account.credentials.keys
    assert account.encrypted_attribute?(:credentials)
    assert_equal @config[:reply_to], account.reply_to
    @config.values_at(:host, :ipv4, :username, :password).each do |value|
      refute_includes response.body, value
      refute_includes account.credentials.to_json, value
      refute_includes settings.inspect, value
    end
    refute_includes response.body, account.credentials.fetch("binding")
    assert_equal ses, @workspace.channel_accounts.find_by!(provider: "aws_ses")
    revision = account.updated_at
    activate
    assert_equal revision, account.reload.updated_at
    @config[:ipv4] = "93.184.216.35"
    get workspace_ses_channel_path(@workspace)
    assert_select "#smtp button", text: "Activate SMTP sender"
    assert_select "#smtp button", text: "Send SMTP test to me", count: 0
    assert_nil RelayMill::Senders::SmtpSettings.for_account(account)
  end

  test "a rotated SMTP profile invalidates an earlier test form even at the same address" do
    activate
    follow_redirect!
    revision = css_select("#smtp input[name=channel_revision]").sole["value"]
    @config[:password] = SecureRandom.hex(20)
    activate
    follow_redirect!
    refute_equal revision, css_select("#smtp input[name=channel_revision]").sole["value"]
    post test_email_workspace_smtp_channel_path(@workspace), params: { authenticity_token: @csrf, channel_revision: revision }
    assert_response :conflict
    assert_select "[role=alert]", text: /sender settings have changed/
    refute_includes response.body, @config[:password]
  end

  test "activation and testing require the active workspace administrator" do
    assert_nil RelayMill::Senders::SmtpSettings.for_workspace(@other.id)
    [ [ @other, :not_found ], [ @workspace, :forbidden ] ].each do |workspace, status|
      @membership.update!(role: "editor") if workspace == @workspace
      patch workspace_smtp_channel_path(workspace), params: { authenticity_token: @csrf }
      assert_response status
      post test_email_workspace_smtp_channel_path(workspace), params: { authenticity_token: @csrf }
      assert_response status
    end
    assert_empty @workspace.channel_accounts
  end

  test "disabled and invalid profiles never create a selectable sender" do
    [ [ :enabled, false ], [ :port, 25 ], [ :port, 587.0 ], [ :password, "" ], [ :username, nil ],
      [ :host, "smtp.example.test:587" ], [ :host, "localhost" ], [ :from_address, "a,b@example.test" ],
      [ :reply_to, "one@example.test\nTwo" ] ].each do |field, value|
      original = @config[field]
      @config[field] = value
      assert_nil settings
      @config[field] = original
    end
    %w[127.0.0.1 0.0.0.0 169.254.1.1 192.168.0.1 10.0.0.1 172.16.0.2 100.64.1.2 198.18.0.1
      192.0.2.1 224.0.0.1 255.255.255.255 999.1.2.3 smtp.example.test 8.8.8.8/32 ::1].each do |ip|
      @config[:ipv4] = ip
      assert_nil settings
    end
    get workspace_ses_channel_path(@workspace)
    assert_select "#smtp button", count: 0
    activate
    assert_response :conflict
    assert_empty @workspace.channel_accounts
  end

  private

  def token
    css_select('meta[name="csrf-token"]').sole["content"]
  end

  def activate(**params)
    patch workspace_smtp_channel_path(@workspace), params: @config.slice(:from_address, :reply_to)
      .merge(authenticity_token: @csrf).merge(params)
  end

  def settings
    RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id)
  end
end
