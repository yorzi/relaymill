# frozen_string_literal: true

require_relative "app"
require_relative "oauth_test_helper"
require "minitest/autorun"

class CredentialContractTest < Minitest::Test
  def setup
    password = SecureRandom.hex(24)
    @user = S0::User.create!(email: "#{SecureRandom.uuid}@example.test", password: password)
    @workspace = S0::Workspace.create!(name: "Juniper")
    @membership = S0::Membership.create!(user: @user, workspace: @workspace)
    @browser = S0::OAuthTestClient.new
    @browser.login!(email: @user.email, password: password)
    @client = @browser.register!(scopes: S0::SCOPES)
  end

  def credentials(scopes)
    @workspace_key, bearer = S0::WorkspaceCredential.issue!(user: @user, workspace: @workspace, scopes: scopes)
    verifier = SecureRandom.urlsafe_base64(48)
    code = @browser.authorize!(client: @client, workspace: @workspace, scopes: scopes, verifier: verifier)
    response = @browser.exchange(client: @client, code: code, verifier: verifier)
    assert_equal 200, response.status
    access = JSON.parse(response.body).fetch("access_token")
    @oauth_key = Doorkeeper::AccessToken.by_token(access)
    [bearer, access]
  end

  def call_tool(token, write: false)
    args = {workspace_id: @workspace.id}
    args[:name] = "Changed" if write
    tool = write ? "workspace_rename_probe" : "workspace_probe"
    body = {jsonrpc: "2.0", id: 3, method: "tools/call", params: {name: tool, arguments: args}}
    @browser.http.post(S0::RESOURCE, JSON.generate(body),
      "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json, text/event-stream",
      "HTTP_AUTHORIZATION" => "Bearer #{token}", "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25")
  end

  def test_read_only_grants_and_stateless_get
    credentials(["mcp:read"]).each do |token|
      assert_equal 200, call_tool(token).status
      denied = call_tool(token, write: true)
      assert_equal 403, denied.status
      assert_includes denied["www-authenticate"], "insufficient_scope"
      assert_equal "Juniper", @workspace.reload.name
      get = @browser.http.get(S0::RESOURCE, {},
        "HTTP_ACCEPT" => "text/event-stream", "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25",
        "HTTP_AUTHORIZATION" => "Bearer #{token}")
      assert_equal 405, get.status
    end
  end

  def test_revoked_credentials_cannot_write
    bearer, oauth = credentials(S0::SCOPES)
    @workspace_key.update!(revoked_at: Time.current)
    assert_equal 200, @browser.revoke(client: @client, token: oauth).status
    [bearer, oauth].each { |token| assert_equal 401, call_tool(token, write: true).status }
    assert_equal "Juniper", @workspace.reload.name
  end

  def test_expiration_and_wrong_audience
    bearer, oauth = credentials(S0::SCOPES)
    @workspace_key.update!(expires_at: 1.minute.ago)
    @oauth_key.update!(created_at: 1.hour.ago)
    [bearer, oauth].each { |token| assert_equal 401, call_tool(token, write: true).status }
    # Use an otherwise active token issued for a different protected resource.
    @oauth_key.update!(created_at: Time.current, resource: S0::ORIGIN + "/another-resource")
    assert_equal 401, call_tool(oauth, write: true).status
    assert_equal "Juniper", @workspace.reload.name
  end

  def test_current_membership_controls_previously_issued_tokens
    tokens = credentials(S0::SCOPES)
    @membership.update!(role: "viewer")
    tokens.each do |token|
      assert_equal 403, call_tool(token, write: true).status
      assert_equal 200, call_tool(token).status
    end
    @membership.destroy!
    tokens.each { |token| assert_equal 401, call_tool(token, write: true).status }
    assert_equal "Juniper", @workspace.reload.name
  end
end
