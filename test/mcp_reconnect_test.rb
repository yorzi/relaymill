# frozen_string_literal: true

require "minitest/autorun"
require_relative "support/mcp_local_client"

class McpReconnectTest < Minitest::Test
  def setup
    @client, @sdk = UNIXSocket.pair
    @initial = consent
    @fresh = consent(state: "second", code_challenge: "second")
  end

  def teardown
    @client.close
    @sdk.close
  end

  def test_explicit_restart_waits_for_the_host_after_the_sdk_reports_denial
    @sdk.puts "denied", JSON.generate(@fresh)
    actual = McpLocalClient.reconnect!(@client, @initial) do
      assert_nil IO.select([ @sdk ], nil, nil, 0)
    end
    assert_equal @fresh, actual
    assert_equal "reconnect\n", @sdk.read_nonblock(1024)
  end

  def test_no_restart_if_either_denial_check_is_missing
    @sdk.puts "ready"
    assert_raises(RuntimeError) { McpLocalClient.reconnect!(@client, @initial) { flunk } }
    @sdk.puts "denied"
    assert_raises(RuntimeError) { McpLocalClient.reconnect!(@client, @initial) { raise "unexpected grant" } }
    assert_nil IO.select([ @sdk ], nil, nil, 0)
  end

  def test_reconnect_requires_the_original_registration_and_fresh_request
    [ { client_id: "another" }, { redirect_uri: "http://127.0.0.1:43001/return" },
      { state: "first" }, { code_challenge: "first" } ].each do |change|
      url = consent(**{ state: "second", code_challenge: "second" }.merge(change))
      @sdk.puts "denied", JSON.generate(url)
      assert_raises(RuntimeError) { McpLocalClient.reconnect!(@client, @initial) { } }
      assert_equal "reconnect\n", @sdk.read_nonblock(1024)
    end
  end

  private
    def consent(**options)
      query = { client_id: "sample", redirect_uri: "http://127.0.0.1:43000/return",
        state: "first", code_challenge: "first" }.merge(options)
      "https://localhost:45000/oauth/authorize?#{URI.encode_www_form(query)}"
    end
end
