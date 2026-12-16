require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/model_dns"

class ModelTransportTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  include WebMock::API

  V4 = "93.184.216.34"
  V6 = "2606:4700:4700::1111"
  METADATA = "https://api.openai.com/v1/models/synthetic"

  setup do
    @setting = LlmSetting.new(provider: "openai", model: "synthetic", api_key: SecureRandom.hex(24))
  end

  test "mocked requests do not consult the environment before the adapter runs" do
    previous = ENV["http_proxy"]
    ENV["http_proxy"] = "http://127.0.0.1:12345"
    assert_nil Faraday.new.proxy
    assert_not_requested :any, /.*/
  ensure
    ENV["http_proxy"] = previous
  end

  test "a direct socket pins one checked answer per call and keeps the provider TLS identity" do
    lookups = []
    answers = [ [ V6, V4 ], [ V4 ], [ "127.0.0.1" ] ]
    adapter = ModelTransport::OpenAI.new
    ModelDns.with(->(host) { lookups << host; answers.shift }) do
      [ V6, V4 ].each do |ip|
        http = adapter.build_connection(request(METADATA))
        assert_equal "api.openai.com", http.address
        assert_equal ip, http.ipaddr
        assert_equal 443, http.port
        refute http.proxy?
        assert http.use_ssl?
        assert_equal OpenSSL::SSL::VERIFY_PEER, http.verify_mode
        assert http.verify_hostname
        assert_equal [ 5, 25, 25, 0 ], [ http.open_timeout, http.read_timeout, http.write_timeout, http.max_retries ]
      end
      assert_raises(Faraday::ConnectionFailed) { adapter.build_connection(request(METADATA)) }
    end
    assert_equal [ "api.openai.com" ] * 3, lookups
    assert_not_requested :any, /.*/
  end

  test "the adapter limits each provider to its own HTTPS routes before resolution" do
    ModelDns.with(->(_) { flunk "Unexpected lookup" }) do
      [ "http://api.openai.com/v1/models/synthetic", "https://api.openai.com:8443/v1/models/synthetic",
        "https://api.anthropic.com/v1/models/synthetic", "https://user@api.openai.com/v1/models/synthetic",
        "#{METADATA}?input=other", "#{METADATA}/other", "http://169.254.169.254/latest/meta-data" ].each do |url|
        assert_raises(Faraday::ConnectionFailed) { ModelTransport::OpenAI.new.build_connection(request(url)) }
      end
      assert_raises(Faraday::ConnectionFailed) { ModelTransport::Anthropic.new.build_connection(request(METADATA)) }
    end
    assert_not_requested :any, /.*/
  end

  test "mixed and failed lookups stop metadata and completions for either provider" do
    answers = %w[127.0.0.1 10.1.2.3 169.254.169.254 100.64.0.1 192.0.2.1 224.0.0.1 :: ::1
      ::ffff:127.0.0.1 64:ff9b::1 fe80::1 fc00::1 ff02::1 2001:db8::1 2002::1 3fff::1 invalid]
    LlmSetting::PROVIDERS.each_key do |provider|
      @setting.provider = provider
      lookups = []
      (answers.map { |ip| [ V4, V6, ip ] } + [ [], SocketError.new, Timeout::Error.new ]).each do |answer|
        resolver = lambda do |host|
          lookups << host
          raise answer if answer.is_a?(Exception)
          answer
        end
        ModelDns.with(resolver) do
          assert_equal :unavailable, ModelConnectionCheck.call(@setting)
          assert_raises(ModelCompletion::Failed) { complete }
        end
      end
      assert_equal [ "api.#{provider}.com" ] * ((answers.size + 3) * 2), lookups
    end
    assert_not_requested :any, /.*/
  end

  test "a redirected completion never resolves another host or forwards the credential" do
    { "openai" => "https://api.openai.com/v1/chat/completions",
      "anthropic" => "https://api.anthropic.com/v1/messages" }.each do |provider, url|
      @setting.provider = provider
      original = stub_request(:post, url).to_return(status: 307, headers: { "Location" => "https://other.invalid/next" })
      lookups = []
      ModelDns.with(->(host) { lookups << host; [ V6 ] }) { assert_raises(ModelCompletion::Failed) { complete } }
      assert_equal [ URI(url).host ], lookups
      assert_requested original, times: 1
    end
    assert_not_requested :any, /other\.invalid/
  end

  private

  def complete
    ModelCompletion.call(@setting, instructions: "Synthetic", input: "Test", max_tokens: 10)
  end

  def request(url)
    { url: URI(url), method: :get, ssl: { verify: false, verify_hostname: false },
      request: { timeout: 25, open_timeout: 5, proxy: { uri: URI("https://proxy.invalid") } } }
  end
end
