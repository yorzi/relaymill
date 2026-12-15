require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class LogPrivacyTest < ActionDispatch::IntegrationTest
  class DiagnosticJob < ApplicationJob
    def perform(_input) = nil
  end

  test "request paths, nested secrets, invalid callbacks and job arguments stay out of the application log" do
    host! "localhost"
    private_value = ->(category, length = 16) do
      SecureRandom.hex(length).tap { |value| TestLogAudit.watch(category, value) }
    end
    key = private_value.call(:api_key)
    callback = private_value.call(:webhook_url)
    signature = private_value.call(:signature)
    bearer = private_value.call(:bearer)
    endpoint = private_value.call(:hook_path, 24)
    link = private_value.call(:unsubscribe)
    recipient = private_value.call(:recipient)
    get new_session_path, params: { setup: { webhook_url: "https://notify.example.test/#{callback}",
      api_key: key, authorization: "Bearer #{bearer}", email: "#{recipient}@example.test" } }
    assert_response :success
    get "/unsubscribe?token=#{link}"
    assert_response :not_found
    post "/mcp", headers: { "Authorization" => "Bearer #{bearer}" }, params: {}, as: :json
    assert_response :unauthorized
    post "/ses/notifications/999999999", params: { Signature: signature, Message: recipient,
      SigningCertURL: "https://example.test/#{key}", nested: { recipient: recipient } }, as: :json
    assert_response :not_found
    post "/ses/notifications/999999999", params: %({"Message":"truncated#{private_value.call(:invalid_json)}),
      headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :not_found
    post "/pro/hooks/orders/#{endpoint}", params: {}, as: :json
    assert_response :not_found
    DiagnosticJob.perform_now(private_value.call(:job_argument))
    Rails.logger.warn("Synthetic rejection with Bearer #{private_value.call(:authorization_header)}")
    TestLogAudit.expect("Started POST \"/pro/hooks/orders/[FILTERED]\"", "Completed 404",
      "Performed LogPrivacyTest::DiagnosticJob", "Synthetic rejection with Bearer [FILTERED]")
  end
end
