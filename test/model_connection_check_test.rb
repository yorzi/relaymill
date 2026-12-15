require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/model_dns"

class ModelConnectionCheckTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  include WebMock::API

  setup do
    @key = SecureRandom.hex(24)
    @setting = LlmSetting.new(provider: "openai", model: "synthetic", api_key: @key)
    @url = "https://api.openai.com/v1/models/synthetic"
  end

  test "checks saved metadata with provider-specific credentials" do
    openai = stub_request(:get, @url).with(headers: { "Authorization" => "Bearer #{@key}" })
      .to_return_json(body: { id: "synthetic" })
    assert_equal :available, ModelConnectionCheck.call(@setting)
    assert_requested openai, times: 1

    @setting.provider = "anthropic"
    anthropic = stub_request(:get, "https://api.anthropic.com/v1/models/synthetic")
      .with(headers: { "x-api-key" => @key, "anthropic-version" => "2023-06-01" })
      .to_return_json(body: { id: "synthetic-revision" })
    assert_equal :available, ModelConnectionCheck.call(@setting)
    assert_requested anthropic, times: 1
  end

  test "returns bounded diagnostics without retrying or following redirects" do
    { 401 => :denied, 403 => :denied, 404 => :invalid_model, 429 => :rate_limited,
      500 => :unavailable, 302 => :unavailable, 200 => :unavailable }.each do |status, expected|
      stub_request(:get, @url).to_return_json(status: status, body: { error: "synthetic" },
        headers: { "Location" => "https://other.invalid/" })
      assert_equal expected, ModelConnectionCheck.call(@setting)
    end
    stub_request(:get, @url).to_timeout
    assert_equal :unavailable, ModelConnectionCheck.call(@setting)
    assert_requested :get, @url, times: 8
  end

  test "rejects a transaction or invalid path before network access" do
    ActiveRecord::Base.transaction do
      assert_raises(OutboundCalls::OpenTransaction) { ModelConnectionCheck.call(@setting) }
    end
    @setting.model = "../models"
    assert_equal :invalid_model, ModelConnectionCheck.call(@setting)
    assert_not_requested :get, /.*/
  end
end
