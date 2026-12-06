# frozen_string_literal: true

require_relative "app"
require "minitest/autorun"
require "rack/mock"

class McpEndpointTest < Minitest::Test
  def setup
    @client = Rack::MockRequest.new(S0::App)
    actor = S0::User.create!(email: "#{SecureRandom.uuid}@example.test", password: SecureRandom.hex(16))
    @own = S0::Workspace.create!(name: "Agate")
    @other = S0::Workspace.create!(name: "Pine")
    S0::Membership.create!(user: actor, workspace: @own)
    @record, @credential = S0::WorkspaceCredential.issue!(user: actor, workspace: @own, scopes: ["mcp:read"])
  end

  def request_tool(name, **arguments)
    body = {jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: name, arguments: arguments}}
    @client.post(S0::RESOURCE, "HTTP_HOST" => URI(S0::ORIGIN).authority, "CONTENT_TYPE" => "application/json",
      "HTTP_ACCEPT" => "application/json, text/event-stream", "HTTP_MCP_PROTOCOL_VERSION" => "2025-11-25",
      "HTTP_AUTHORIZATION" => "Bearer #{@credential}", input: JSON.generate(body))
  end

  def test_foreign_and_missing_workspaces_have_the_same_result
    foreign = request_tool("workspace_probe", workspace_id: @other.id)
    missing = request_tool("workspace_probe", workspace_id: -1)

    assert_equal 200, foreign.status
    foreign_result = JSON.parse(foreign.body).fetch("result")
    assert_equal true, foreign_result.fetch("isError")
    assert_equal "Workspace unavailable", foreign_result.fetch("content").first.fetch("text")
    assert_equal foreign_result, JSON.parse(missing.body).fetch("result")
  end

  def test_denied_write_does_not_poison_next_read_or_survive_revocation
    denied = request_tool("workspace_rename_probe", workspace_id: @own.id, name: "Replacement")
    assert_equal 403, denied.status
    assert_includes denied["www-authenticate"], 'scope="mcp:write"'
    assert_equal "Agate", @own.reload.name

    allowed = request_tool("workspace_probe", workspace_id: @own.id)
    assert_equal 200, allowed.status
    assert_equal "Agate", JSON.parse(allowed.body).fetch("result").fetch("content").first.fetch("text")

    @record.update!(revoked_at: Time.current)
    assert_equal 401, request_tool("workspace_probe", workspace_id: @own.id).status
  end

  def test_protocol_endpoint_does_not_claim_workspace_or_legacy_subroutes
    headers = {"HTTP_HOST" => URI(S0::ORIGIN).authority}
    %w[/mcp/acme /mcp/other /mcp/messages /mcp/sse].each do |path|
      assert_raises(ActionController::RoutingError) { @client.post(S0::ORIGIN + path, headers) }
    end
    assert_equal 404, @client.post(S0::RESOURCE + ".json", headers).status
  end
end
