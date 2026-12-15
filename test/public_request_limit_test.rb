require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class PublicRequestLimitTest < ActiveSupport::TestCase
  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "limits-#{SecureRandom.hex(8)}"
    @client = Rack::MockRequest.new(Rails.application)
    travel_to Time.current.change(sec: 58)
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
  end

  test "MCP shares a budget across its operations, separate from identity and receipt traffic" do
    assert_kind_of SolidCache::Store, Rails.cache
    120.times { assert_equal 401, request(:post, "/mcp").status }
    throttled(:get, "/mcp")
    throttled(:delete, "/mcp/")
    assert_equal 200, request(:get, "/session/new").status
    assert_equal 404, request(:post, "/ses/notifications/999999999").status
    assert_equal 401, request(:post, "/mcp", ip: "192.0.2.42").status
    travel 3.seconds
    assert_equal 401, request(:post, "/mcp").status
  end

  test "withdrawal remains available when tracking or the confirmation page is busy" do
    240.times { assert_equal 404, request(:get, "/mail/probe").status }
    throttled(:get, "/mail/open")
    240.times { assert_equal 404, request(:get, "/unsubscribe").status }
    throttled(:head, "/unsubscribe")
    239.times { assert_equal 404, request(:post, "/unsubscribe").status }
    identity = Workspace.create!(name: "Studio").contacts.create!(email: "reader@example.test").channel_identities.sole
    token = TopicUnsubscribe.issue(identity, topic: "news")
    TestLogAudit.watch(:one_click, token)
    target = TopicUnsubscribe.resolve(token)
    refute TopicUnsubscribe.recorded?(target)
    response = @client.post("/unsubscribe?token=#{Rack::Utils.escape(token)}", "REMOTE_ADDR" => "192.0.2.41",
      "HTTP_HOST" => "localhost", params: { "List-Unsubscribe" => "One-Click" })
    assert_equal 200, response.status
    assert TopicUnsubscribe.recorded?(target)
    throttled(:post, "/unsubscribe/")
    assert_equal 404, request(:post, "/unsubscribe", ip: "192.0.2.42").status
    travel 3.seconds
    assert_equal 404, request(:post, "/unsubscribe").status
  end

  test "SES shares one sender IP budget across accounts and resets in the next minute" do
    600.times { assert_equal 404, request(:post, "/ses/notifications/999999998").status }
    throttled(:post, "/ses/notifications/999999999")
    assert_equal 404, request(:post, "/unsubscribe").status
    assert_equal 404, request(:post, "/ses/notifications/999999999", ip: "192.0.2.42").status
    travel 3.seconds
    assert_equal 404, request(:post, "/ses/notifications/999999999").status
  end

  private

  def request(method, path, ip: "192.0.2.41")
    @client.request(method.to_s.upcase, path, "REMOTE_ADDR" => ip, "HTTP_HOST" => "localhost")
  end

  def throttled(method, path)
    response = request(method, path)
    assert_equal 429, response.status
    assert_equal "2", response["Retry-After"]
  end
end
