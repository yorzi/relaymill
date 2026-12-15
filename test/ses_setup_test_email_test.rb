require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class SesSetupTestEmailTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  include WebMock::API

  setup do
    @account = ChannelAccount.new(provider: "aws_ses", region: "us-east-1", from_address: "sender@example.test",
      credentials: { "access_key_id" => SecureRandom.hex(10), "secret_access_key" => SecureRandom.hex(20) })
    @user = User.new(email_address: "tester@example.test")
    @url = "https://email.us-east-1.amazonaws.com/v2/email/outbound-emails"
  end

  test "signs one fixed setup message to the requesting user" do
    request = stub_request(:post, @url).with do |req|
      mail = JSON.parse(req.body)
      req.headers.fetch("Authorization").include?("Credential=#{@account.credentials.fetch("access_key_id")}/") &&
        mail["Destination"] == { "ToAddresses" => [ @user.email_address ] } &&
        mail["FromEmailAddress"] == @account.from_address &&
        mail.dig("Content", "Simple", "Subject", "Data") == "RelayMill channel test"
    end.to_return_json(body: { MessageId: "synthetic-provider-id" })
    assert_equal :accepted, deliver
    assert_requested request, times: 1
  end

  test "dispatch pause holds channel diagnostics and preview copies before any SES request" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    request = stub_request(:post, @url).to_return_json(body: { MessageId: "synthetic-id" })
    sender = RelayMill::Senders::Registry.fetch(:aws_ses)
    [ "1", "", "true" ].each do |flag|
      ENV["RELAYMILL_PAUSE_DISPATCH"] = flag
      assert_equal :paused, deliver
      assert_equal :paused, sender.test_message(account: @account, user: @user, subject: "Draft", text: "Preview")
    end
    assert_not_requested request
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    assert_equal :accepted, deliver
    assert_requested request, times: 1
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "separates rejection and uncertain acceptance without retrying" do
    stub_request(:post, @url).to_return_json(status: 400, body: { message: "Invalid sender" })
    assert_equal :rejected, deliver
    stub_request(:post, @url).to_return_json(status: 503, body: { message: "Unavailable" })
    assert_equal :unknown, deliver
    stub_request(:post, @url).to_timeout
    assert_equal :unknown, deliver
    stub_request(:post, @url).to_return_json(body: {})
    assert_equal :unknown, deliver
    assert_requested :post, @url, times: 4
  end

  test "only a successful structured response with a usable SES identifier confirms the test" do
    responses = [ "{", "42", "null", "[]", '{"MessageId":"one","MessageId":"two"}' ]
    [ 3, false, true, {}, [], " ", "two words", "token\n", "x" * 257 ].each do |id|
      responses << { MessageId: id }.to_json
    end
    responses.each do |body|
      stub_request(:post, @url).to_return(body: body)
      assert_equal :unknown, deliver
    end
    [ 201, 202, 302, 307, 400, 408, 429, 503 ].each do |status|
      stub_request(:post, @url).to_return_json(status: status, headers: { "Location" => "https://unused.invalid/" },
        body: { MessageId: "inconsistent" })
      assert_equal :unknown, deliver
    end
    stub_request(:post, @url).to_return(status: 408)
    assert_equal :unknown, deliver
    assert_requested :post, @url, times: responses.size + 9
    assert_not_requested :any, /unused\.invalid/
  end

  test "conflicting response signals never give retry authorization" do
    sender = RelayMill::Senders::Registry.fetch(:aws_ses)
    payload = { from_email_address: @account.from_address, destination: { to_addresses: [ @user.email_address ] },
      content: { simple: { subject: { data: "Test" }, body: { text: { data: "Synthetic copy" } } } } }
    { "MessageRejected" => 400, "TooManyRequestsException" => 429, "SendingPausedException" => 400 }.each do |code, status|
      headers = { "x-amzn-errortype" => code }
      stub_request(:post, @url).to_return_json(status: status, headers: headers, body: { message: "Refused" })
      assert_equal [ "failed", nil, code ], sender.submit_marketing(account: @account, payload: payload)
      stub_request(:post, @url).to_return_json(status: status, headers: headers, body: { code: "Different" })
      assert_equal [ "unknown", nil ], sender.submit_marketing(account: @account, payload: payload)
      stub_request(:post, @url).to_return_json(headers: headers, body: { MessageId: "ambiguous" })
      assert_equal [ "unknown", nil ], sender.submit_marketing(account: @account, payload: payload)
    end
    assert_requested :post, @url, times: 9
  end

  test "malformed diagnostics cannot confirm account readiness" do
    url = "https://email.us-east-1.amazonaws.com/v2/email/account"
    sender = RelayMill::Senders::Registry.fetch(:aws_ses)
    [ "{", "17", '{"SendingEnabled":"true","ProductionAccessEnabled":true}', '{"SendingEnabled":true,"SendQuota":42}' ].each do |body|
      stub_request(:get, url).to_return(body: body)
      assert_equal :unavailable, sender.account_status(account: @account)
    end
    assert_requested :get, url, times: 4
    assert_not_requested :post, /.*/
  end

  test "requires a known region and closed transaction before network access" do
    ActiveRecord::Base.transaction do
      assert_raises(OutboundCalls::OpenTransaction) { deliver }
    end
    @account.region = "invalid"
    assert_equal :configuration, deliver
    assert_not_requested :post, /.*/
  end

  test "reads the regional account flags without sending a message" do
    url = "https://email.us-east-1.amazonaws.com/v2/email/account"
    sender = RelayMill::Senders::Registry.fetch(:aws_ses)
    [
      [ { SendingEnabled: true, ProductionAccessEnabled: true }, :production ],
      [ { SendingEnabled: true, ProductionAccessEnabled: false }, :sandbox ],
      [ { SendingEnabled: false, ProductionAccessEnabled: true }, :disabled ],
      [ { SendingEnabled: true }, :unavailable ],
      [ {}, :unavailable ]
    ].each do |body, expected|
      stub_request(:get, url).to_return_json(body: body)
      assert_equal expected, sender.account_status(account: @account)
    end
    stub_request(:get, url).to_return_json(status: 403, body: {})
    assert_equal :denied, sender.account_status(account: @account)
    stub_request(:get, url).to_timeout
    assert_equal :unavailable, sender.account_status(account: @account)
    assert_requested :get, url, times: 7
    assert_not_requested :post, /.*/
  end

  private

  def deliver
    RelayMill::Senders::Registry.fetch(:aws_ses).setup_test(account: @account, user: @user)
  end
end
