# frozen_string_literal: true

require "net/http"
require "base64"

# Shared by the grant and concurrent checks on the disposable Rails host.
module McpLoopbackClient
  VERSION = "2025-11-25"

  private

  def use_loopback(origin)
    @origin = URI(origin)
    raise unless @origin.scheme == "http" && @origin.host == "127.0.0.1"
  end

  # Every request is pinned to the ephemeral server. No proxy or redirects.
  def send_local(request, status = 200)
    reply = Net::HTTP.start(@origin.host, @origin.port, nil, read_timeout: 20) { |http| http.request(request) }
    raise unless reply.code.to_i == status
    reply
  end

  def authorize(callback, scope: "mcp:read mcp:write")
    resource = "#{@origin}/mcp"
    metadata = "/.well-known/oauth-protected-resource/mcp"
    challenge = send_local(Net::HTTP::Post.new("/mcp"), 401)
    raise unless challenge["www-authenticate"].include?(%(resource_metadata="#{@origin}#{metadata}"))
    protected = JSON.parse(send_local(Net::HTTP::Get.new(metadata)).body)
    raise unless protected["resource"] == resource && protected["authorization_servers"] == [ @origin.to_s ]
    doc = JSON.parse(send_local(Net::HTTP::Get.new("/.well-known/oauth-authorization-server")).body)
    raise unless doc["issuer"] == @origin.to_s && doc["code_challenge_methods_supported"].include?("S256")
    { registration: "register", authorization: "authorize", token: "token" }.each do |field, path|
      raise unless doc["#{field}_endpoint"] == "#{@origin}/oauth/#{path}"
    end
    registration = Net::HTTP::Post.new("/oauth/register", "Content-Type" => "application/json")
    registration.body = JSON.generate(client_name: "Local host check", redirect_uris: [ callback ], scope: scope)
    id = JSON.parse(send_local(registration, 201).body).fetch("client_id")
    state = SecureRandom.hex(24)
    verifier = SecureRandom.urlsafe_base64(48)
    shared = { client_id: id, redirect_uri: callback, resource: resource }
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    query = URI.encode_www_form(shared.merge(scope: scope, state: state, response_type: "code",
      code_challenge: challenge, code_challenge_method: "S256"))
    code, returned = yield "#{@origin}/oauth/authorize?#{query}"
    raise unless returned == state
    exchange = Net::HTTP::Post.new("/oauth/token")
    exchange.set_form_data(shared.merge(code: code, grant_type: "authorization_code", code_verifier: verifier))
    grant = JSON.parse(send_local(exchange).body)
    raise unless grant.fetch("scope") == scope && !grant.key?("refresh_token")
    token = grant.fetch("access_token")
    TestLogAudit.watch(:native, token)
    TestLogAudit.watch(:verifier, verifier)
    token
  end

  def initialize_client(key)
    result = rpc(key, "initialize", { protocolVersion: VERSION, capabilities: {}, clientInfo: { name: "Grants", version: "1" } })
    raise unless result.fetch("protocolVersion") == VERSION
    rpc(key, "notifications/initialized", {})
  end

  def rpc(key, method, params, label = nil, status: 200)
    id = SecureRandom.hex(8) unless method.start_with?("notifications/")
    request = Net::HTTP::Post.new("/mcp", "Authorization" => "Bearer #{key}", "MCP-Protocol-Version" => VERSION,
      "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream")
    request["X-Test-Pair"] = label if label
    request.body = JSON.generate({ jsonrpc: "2.0", id: id, method: method, params: params }.compact)
    return send_local(request, 202) unless id

    response = send_local(request, status)
    return unless status == 200

    result = JSON.parse(response.body)
    raise unless result["id"] == id && result["jsonrpc"] == "2.0"
    result.fetch("result")
  end

  def call(key, name, arguments, label = nil)
    result = rpc(key, "tools/call", { name: name, arguments: arguments }, label)
    data = result.fetch("structuredContent")
    raise unless data == JSON.parse(result.fetch("content").sole.fetch("text")) && !!result["isError"] == data.key?("code")
    data
  end
end
