require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class SesPreflightTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false
  include WebMock::API

  API = "https://email.eu-west-1.amazonaws.com/v2/email"
  DOMAIN = "news.example.test"
  IDENTITY = "#{API}/identities/#{DOMAIN}"
  SET = "#{API}/configuration-sets/saved-route"
  TOPIC = "arn:aws:sns:eu-west-1:123456789012:private-topic"

  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "preflight-#{SecureRandom.hex(6)}"
    @workspace = Workspace.create!(name: "Station")
    @password = SecureRandom.hex(16)
    @user = User.create!(email_address: "#{SecureRandom.hex(6)}@example.test", password: @password)
    @membership = @workspace.memberships.create!(user: @user, role: "admin")
    @account = @workspace.configure_ses!(region: "eu-west-1", from_address: "operator@News.example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    @revision = @account.updated_at.utc.iso8601(6)
    @settings = { enabled: false, workspace_id: @workspace.id, from_address: @account.from_address, region: @account.region,
      channel_revision: @revision, topic_arn: TOPIC, configuration_set: "saved-route" }
    Rails.application.config.x.ses_marketing = { "channel_#{@account.id}".to_sym => @settings }
    @quota = { Max24HourSend: 200, SentLast24Hours: 10.5, MaxSendRate: 1.5 }
    @identity = { IdentityType: "DOMAIN", VerifiedForSendingStatus: true, VerificationStatus: "SUCCESS",
      DkimAttributes: { SigningEnabled: true, Status: "SUCCESS" },
      MailFromAttributes: { MailFromDomain: "bounce.#{DOMAIN}", MailFromDomainStatus: "SUCCESS", BehaviorOnMxFailure: "REJECT_MESSAGE" } }
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
    Rails.application.config.x.ses_marketing = {}
    @bootstrap&.destroy!
    @workspace.destroy!
    @user.destroy!
    assert_not_requested :post, /.*/
  end

  test "the operator checks the saved regional route while marketing stays off" do
    sign_in
    get workspace_ses_channel_path(@workspace)
    assert_select "#ses-preflight button", text: "Run read-only SES checks"
    assert_select "#ses-preflight input[name=channel_revision][value=?]", @revision
    assert_not_requested :any, /.*/
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    stub_feedback([ destination(%w[SEND DELIVERY]), destination(%w[BOUNCE COMPLAINT]) ])
    assert_no_difference %w[Delivery.count DeliveryAttempt.count BroadcastApproval.count SolidQueue::Job.count] do
      post @path, params: @params.merge(region: "us-west-2", from_address: "someone@other.test", configuration_set: "other")
    end
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_select "#ses-preflight li", count: 7
    [ /production access/, /189 more recipients.*1.5 per second/, /domain verified/, /signing enabled/,
      /reject messages/, /enabled on this set/, /cover send, delivery, bounce and complaint/ ].each do |match|
      assert_select "#ses-preflight li", text: match
    end
    [ TOPIC, "saved-route", *@account.credentials.values ].each { |value| refute_includes response.body, value }
    assert_equal @revision, @account.reload.updated_at.utc.iso8601(6)
    assert_nil Broadcasts::MarketingProfile.for(@account)
    get workspace_ses_channel_path(@workspace)
    assert_select "#ses-preflight li", count: 0
    assert_requested :get, /.*/, times: 4
  end

  test "an operator must still administer the selected workspace and post with CSRF" do
    sign_in(operator: false)
    get workspace_ses_channel_path(@workspace)
    assert_select "#ses-preflight", count: 0
    post @path, params: @params
    assert_response :forbidden
    grant_operator
    post @path, params: @params.except(:authenticity_token)
    assert_response :unprocessable_content
    post preflight_workspace_ses_channel_path(-1), params: @params
    assert_response :not_found
    @membership.update!(role: "editor")
    post @path, params: @params
    assert_response :forbidden
    assert_not_requested :any, /.*/
  end

  test "the saved account check still contacts SES under each hold but never sends mail" do
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    sign_in
    assert_select "#ses-status-hint", text: /contacts Amazon SES.*does not send email/
    stub_account
    [ [ "1", "0", "en", /paused.*still contacts Amazon SES/ ],
      [ "0", "1", "zh-CN", /停发期间.*仍会.*Amazon SES.*不会发送邮件/ ] ].each_with_index do |(held, restoring, language, hint), index|
      ENV["RELAYMILL_PAUSE_DISPATCH"] = held
      ENV["RELAYMILL_RESTORE_REVIEW"] = restoring
      @user.update!(locale: language)
      get workspace_ses_channel_path(@workspace)
      assert_response :success
      assert_select "#ses-status-hint", text: hint, count: 1
      assert_select 'form[action$="/account_status"] button[aria-describedby="saved-sender ses-status-hint"]', count: 1
      assert_select 'form[action$="/test_email"], #ses-preflight button', count: 0
      assert_requested :get, /./, times: index
      assert_no_difference %w[Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
        post account_status_workspace_ses_channel_path(@workspace), params: @params
      end
      assert_redirected_to workspace_ses_channel_path(@workspace)
      assert_requested :get, "#{API}/account", times: index + 1
      assert_requested :get, /./, times: index + 1
    end
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
  end

  test "pause and stale revisions stop reads and rotation during the last read discards every finding" do
    sign_in
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    post @path, params: @params
    assert_select "#ses-preflight [role=alert]", text: /paused/
    assert_select "#ses-preflight button", count: 0
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    post @path, params: @params.merge(channel_revision: "stale")
    assert_response :conflict
    assert_not_requested :any, /.*/
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    stub_request(:get, SET).to_return_json(body: {})
    stub_request(:get, "#{SET}/event-destinations").to_return do
      @account.update!(credentials: { access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20) }.stringify_keys)
      { body: "{}" }
    end
    post @path, params: @params
    assert_response :conflict
    assert_select "#ses-preflight [role=alert]", text: /channel changed/
    assert_select "#ses-preflight li", count: 0
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].each do |hold|
    test "#{hold} during any preflight read stops the remaining reads and clears the report" do
      previous = ENV[hold]
      sign_in
      @user.update!(locale: "zh-CN") if hold == "RELAYMILL_RESTORE_REVIEW"
      1.upto(4) do |limit|
        ENV[hold] = "0"
        reads = interrupt_preflight_at(limit) { ENV[hold] = "1" }
        assert_no_difference %w[Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
          post @path, params: @params
        end
        assert_equal (0...limit).to_a, reads
        assert_response :success
        assert_select "#ses-preflight [role=alert]", text: /paused|暂停投递/
        assert_select "#ses-preflight li, #ses-preflight button", count: 0
      end
    ensure
      ENV[hold] = previous
    end
  end

  test "rotating the saved sender during a read stops all later requests with the old settings" do
    sign_in
    1.upto(3) do |limit|
      revision = @account.reload.updated_at.utc.iso8601(6)
      @settings[:channel_revision] = revision
      reads = interrupt_preflight_at(limit) { ChannelAccount.find(@account.id).touch }
      post @path, params: @params.merge(channel_revision: revision)
      assert_equal (0...limit).to_a, reads
      assert_response :conflict
      assert_select "#ses-preflight li", count: 0
      assert_select "#ses-preflight input[name=channel_revision][value=?]", @account.reload.updated_at.utc.iso8601(6)
    end
  end

  test "a stale account instance cannot initiate preflight or an identity preview" do
    stale = ChannelAccount.find(@account.id)
    ChannelAccount.find(@account.id).touch
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    stub_feedback([])
    assert_equal :stale, public_identity
    assert_equal :stale, RelayMill::Senders::AwsSes.preflight(account: stale, revision: @revision)
    assert_not_requested :any, /.*/
  end

  test "removing the channel during a read discards the report and stops further requests" do
    reads = interrupt_preflight_at(2) { ChannelAccount.find(@account.id).destroy! }
    assert_equal :stale, RelayMill::Senders::AwsSes.preflight(account: @account, revision: @revision)
    assert_equal [ 0, 1 ], reads
  end

  test "identity preview discards a response if restore review started during the lookup" do
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    stub_request(:get, IDENTITY).to_return do
      ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
      { status: 403, body: "{}" }
    end
    assert_equal :paused, public_identity
    assert_requested :get, IDENTITY, times: 1
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "incomplete identity, sandbox, fallback, paused set and misrouted events stay distinct" do
    stub_account(production: false)
    @identity[:VerificationStatus] = "PENDING"
    @identity[:DkimAttributes][:SigningEnabled] = false
    @identity[:MailFromAttributes][:BehaviorOnMxFailure] = "USE_DEFAULT_VALUE"
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    stub_feedback([ destination(%w[SEND DELIVERY]), destination(%w[BOUNCE], enabled: false),
      destination(%w[COMPLAINT], topic: "#{TOPIC}-other") ], enabled: false)
    assert_equal %i[sandbox remaining verify_domain check_dkim fallback check_set check_events], states
    @identity[:MailFromAttributes][:MailFromDomain] = "different#{DOMAIN}"
    @identity[:IdentityType] = "EMAIL_ADDRESS"
    @identity[:VerificationStatus] = "SUCCESS"
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    assert_equal %i[verify_domain check_dkim check_mail_from], states[2, 3]
  end

  test "event gaps list only the required events missing from enabled routes to this topic" do
    sign_in
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    stub_feedback([ destination(%w[DELIVERY SEND SEND private-provider-value]),
      destination(%w[BOUNCE], enabled: false), destination(%w[COMPLAINT], topic: "#{TOPIC}-other") ])
    assert_no_difference %w[Delivery.count DeliveryAttempt.count BroadcastApproval.count SolidQueue::Job.count] do
      [ [ "en", /do not cover bounce \(BOUNCE\) and complaint \(COMPLAINT\)/ ],
        [ "zh-CN", /未覆盖退信（BOUNCE）、投诉（COMPLAINT）/ ] ].each do |language, expected|
        @user.update!(locale: language)
        post @path, params: @params
        assert_response :success
        assert_select "#ses-preflight li", count: 7
        assert_select "#ses-preflight li", text: expected, count: 1
        line = css_select("#ses-preflight li").last.text
        refute_match(/SEND|DELIVERY/, line)
        [ TOPIC, "saved-route", "private-provider-value" ].each { |raw| refute_includes response.body, raw }
      end
    end
    assert_requested :get, /.*/, times: 8
  end

  test "event coverage is a union and missing labels never substitute for unavailable checks" do
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    events = -> { RelayMill::Senders::AwsSes.preflight(account: @account, revision: @revision).fetch(:events) }
    stub_feedback([])
    assert_equal %w[SEND DELIVERY BOUNCE COMPLAINT], events.call.values.fetch(:missing)
    stub_feedback([ destination(%w[DELIVERY]), destination(%w[BOUNCE COMPLAINT]) ])
    assert_equal %w[SEND], events.call.values.fetch(:missing)
    stub_feedback([ destination(%w[SEND DELIVERY]), destination(%w[BOUNCE COMPLAINT]) ])
    assert_equal [ :covered, {} ], events.call.deconstruct
    stub_request(:get, "#{SET}/event-destinations").to_timeout
    assert_equal [ :unavailable, {} ], events.call.deconstruct
    assert_requested :get, /.*/, times: 16
  end

  test "an omitted destination list or incomplete matching route gives no event diagnosis" do
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    stub_feedback([])
    [ {}, { EventDestinations: nil }, { EventDestinations: [ destination(nil) ] },
      { EventDestinations: [ destination(%w[SEND DELIVERY]).except(:Enabled) ] } ].each do |body|
      stub_request(:get, "#{SET}/event-destinations").to_return_json(body: body)
      check = RelayMill::Senders::AwsSes.preflight(account: @account, revision: @revision).fetch(:events)
      assert_equal [ :unavailable, {} ], check.deconstruct
    end
    assert_requested :get, /.*/, times: 16
  end

  test "only exact operator bindings allow the set queries" do
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: {})
    original = @settings.dup
    [ { channel_revision: "old" }, { workspace_id: -1 }, { region: "us-east-1" }, { from_address: "different@example.test" },
      { topic_arn: TOPIC.sub("eu-west-1", "us-east-1") }, { configuration_set: "../other" } ].each do |change|
      @settings.replace(original.merge(change))
      assert_equal %i[production remaining verify_domain check_dkim check_mail_from unmatched], states
    end
    assert_not_requested :get, %r{/configuration-sets}
  end

  test "quota never overstates a partial recipient and tolerates absent or unlimited values" do
    @settings.clear
    stub_request(:get, IDENTITY).to_return_json(body: {})
    [ [ { SentLast24Hours: 199.2 }, :exhausted ], [ { SentLast24Hours: 201 }, :exhausted ],
      [ { Max24HourSend: -1 }, :unlimited ], [ { Max24HourSend: -2 }, :unavailable ],
      [ { SentLast24Hours: nil }, :unavailable ], [ { MaxSendRate: 0 }, :unavailable ] ].each do |change, expected|
      stub_account(quota: @quota.merge(change))
      assert_equal expected, states[1]
    end
  end

  test "partial failures retain independent checks without reflecting raw errors or retrying" do
    sign_in
    @user.update!(locale: "zh-CN")
    stub_request(:get, "#{API}/account").to_timeout
    stub_request(:get, IDENTITY).to_return_json(status: 404, body: { message: "hidden-provider-data" })
    stub_request(:get, SET).to_return_json(status: 403, body: { message: "hidden-provider-data" })
    stub_request(:get, "#{SET}/event-destinations").to_return_json(status: 503, body: {})
    post @path, params: @params
    assert_response :success
    assert_select "#ses-preflight li", text: /未找到资源/, count: 3
    assert_select "#ses-preflight li", text: /拒绝访问/, count: 1
    assert_select "#ses-preflight li", text: /暂时无法取得 SES 账号状态/, count: 1
    assert_select "#ses-preflight li", text: /未取得可靠结果/, count: 2
    refute_includes response.body, "hidden-provider-data"
    assert_requested :get, /.*/, times: 4
  end

  test "a malformed response and non-finite quota do not produce a success" do
    @settings.clear
    stub_account(quota: @quota.merge(SentLast24Hours: "NaN"))
    stub_request(:get, IDENTITY).to_return(body: "{")
    assert_equal %i[production unavailable unavailable unavailable unavailable unmatched], states
  end

  test "malformed nested values never become successful checks or stop independent reads" do
    stub_account
    stub_request(:get, IDENTITY).to_return_json(body: @identity.merge(DkimAttributes: 42))
    stub_feedback([ destination(%w[SEND DELIVERY BOUNCE COMPLAINT]) ], enabled: "true")
    assert_equal %i[production remaining unavailable unavailable unavailable unavailable covered], states
    stub_request(:get, IDENTITY).to_return_json(body: @identity.merge(Policies: []))
    stub_feedback([ nil ])
    assert_equal %i[production remaining unavailable unavailable unavailable enabled unavailable], states
    stub_account(quota: @quota.merge(SentLast24Hours: "not a number"))
    stub_request(:get, IDENTITY).to_return_json(body: @identity.merge(FutureField: true))
    stub_feedback([ destination(%w[SEND DELIVERY BOUNCE COMPLAINT]) ])
    assert_equal %i[unavailable unavailable verified signing reject enabled covered], states
    assert_requested :get, /.*/, times: 12
  end

  test "an identity lookup projects three exact Easy DKIM targets and the custom envelope even while verification is pending" do
    @identity[:DkimAttributes].merge!(SigningAttributesOrigin: "AWS_SES", SigningHostedZone: "dkim.eu-west-1.amazonses.com.",
      Tokens: %w[First second third], Status: "PENDING")
    @identity[:MailFromAttributes][:MailFromDomainStatus] = "PENDING"
    @identity[:Policies] = { "private" => "private-policy" }
    stub_request(:get, IDENTITY).to_return_json(body: @identity)
    assert_equal({ domain: DOMAIN, mail_from_domain: "bounce.#{DOMAIN}", region: "eu-west-1",
      dkim_targets: %w[first second third].to_h { |token| [ token, "#{token}.dkim.eu-west-1.amazonses.com" ] } }, public_identity.to_h)
    assert_requested :get, /.*/, times: 1
  end

  test "never guesses a zone, accepts a partial or duplicate set, or returns an unrelated envelope" do
    dkim = { SigningAttributesOrigin: "AWS_SES", SigningHostedZone: "dkim.amazonses.com", Tokens: %w[first second third] }
    [ { SigningAttributesOrigin: "EXTERNAL" }, { SigningHostedZone: nil }, { SigningHostedZone: "dkim.amazonses.com.unrelated.test" },
      { Tokens: %w[first second] }, { Tokens: %w[first FIRST third] }, { Tokens: %w[first second bad.label] } ].each do |change|
      stub_request(:get, IDENTITY).to_return_json(body: @identity.merge(DkimAttributes: dkim.merge(change)))
      assert_equal :incomplete, public_identity
    end
    @identity[:DkimAttributes] = dkim
    [ nil, DOMAIN, "different#{DOMAIN}", "bounce.#{DOMAIN}.unrelated.test" ].each do |domain|
      @identity[:MailFromAttributes][:MailFromDomain] = domain
      stub_request(:get, IDENTITY).to_return_json(body: @identity)
      assert_equal :incomplete, public_identity
    end
  end

  test "identity preview shares pause, authorization errors and revision guards with the report" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    assert_equal :paused, public_identity
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    assert_equal :stale, RelayMill::Senders::AwsSes.public_identity(account: @account, revision: "old")
    assert_not_requested :any, /.*/
    stub_request(:get, IDENTITY).to_return_json(status: 403, body: { message: "private-data" })
    assert_equal :denied, public_identity
    stub_request(:get, IDENTITY).to_timeout
    assert_equal :unavailable, public_identity
    stub_request(:get, IDENTITY).to_return do
      ChannelAccount.find(@account.id).touch
      { body: "{}" }
    end
    assert_equal :stale, public_identity
    assert_requested :get, /.*/, times: 3
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "the adapter rejects an open transaction or unsupported region before network access" do
    ActiveRecord::Base.transaction { assert_raises(OutboundCalls::OpenTransaction) { states } }
    @account.region = "unsupported"
    assert_equal :configuration, RelayMill::Senders::AwsSes.preflight(account: @account, revision: @revision)
    assert_not_requested :any, /.*/
  end

  private

  def grant_operator
    @bootstrap = InstanceBootstrap.create!(id: 1, operator: @user, expires_at: 1.minute.ago)
  end

  def sign_in(operator: true)
    grant_operator if operator
    get new_session_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
    get workspace_ses_channel_path(@workspace)
    @path = preflight_workspace_ses_channel_path(@workspace)
    @params = { authenticity_token: css_select('meta[name="csrf-token"]').sole["content"], channel_revision: @revision }
  end

  def interrupt_preflight_at(limit)
    reads = []
    [ "#{API}/account", IDENTITY, SET, "#{SET}/event-destinations" ].each_with_index do |url, index|
      stub_request(:get, url).to_return do
        reads << index
        yield if reads.size == limit
        { body: "{}" }
      end
    end
    reads
  end

  def stub_account(quota: @quota, production: true)
    stub_request(:get, "#{API}/account").to_return_json(body: { SendingEnabled: true, ProductionAccessEnabled: production, SendQuota: quota })
  end

  def destination(events, enabled: true, topic: TOPIC)
    { Name: "route", Enabled: enabled, MatchingEventTypes: events, SnsDestination: { TopicArn: topic } }
  end

  def stub_feedback(destinations, enabled: true)
    stub_request(:get, SET).to_return_json(body: { ConfigurationSetName: "saved-route", SendingOptions: { SendingEnabled: enabled } })
    stub_request(:get, "#{SET}/event-destinations").to_return_json(body: { EventDestinations: destinations })
  end

  def public_identity
    RelayMill::Senders::Registry.fetch(:aws_ses).public_identity(account: @account, revision: @revision)
  end

  def states
    RelayMill::Senders::AwsSes.preflight(account: @account, revision: @revision).values.map(&:state)
  end
end
