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

  test "requires a known region and closed transaction before network access" do
    ActiveRecord::Base.transaction do
      assert_raises(OutboundCalls::OpenTransaction) { deliver }
    end
    @account.region = "invalid"
    assert_equal :configuration, deliver
    assert_not_requested :post, /.*/
  end

  private

  def deliver
    RelayMill::Senders::Registry.fetch(:aws_ses).setup_test(account: @account, user: @user)
  end
end
