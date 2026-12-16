module McpConsentFixture
  extend ActiveSupport::Concern

  ISSUER = "https://localhost"
  CALLBACK = "http://127.0.0.1:43210/callback?native=1"

  included do
    setup do
      @origin = ENV["RELAYMILL_MCP_ORIGIN"]
      ENV["RELAYMILL_MCP_ORIGIN"] = ISSUER
      @prefix = Rack::Attack.cache.prefix
      Rack::Attack.cache.prefix = "oauth-#{SecureRandom.hex(8)}"
      host! "localhost"
      https!
      @password = SecureRandom.hex(18)
      @user = User.create!(email_address: "consent@example.test", password: @password)
      @editor = Workspace.create!(name: "Studio").memberships.create!(user: @user, role: "editor")
      @viewer = Workspace.create!(name: "Gallery").memberships.create!(user: @user, role: "viewer")
      @verifier = SecureRandom.urlsafe_base64(36)
      @state = SecureRandom.urlsafe_base64
      @challenge = Doorkeeper::AccessGrant.generate_code_challenge(@verifier)
      TestLogAudit.watch(:oauth_request, @state, @challenge, @verifier)
      @fields = { client_id: register, response_type: "code", redirect_uri: CALLBACK, scope: "mcp:read mcp:write",
        resource: "#{ISSUER}/mcp", code_challenge: @challenge, code_challenge_method: "S256", state: @state }
    end

    teardown do
      ENV["RELAYMILL_MCP_ORIGIN"] = @origin
      Rack::Attack.cache.prefix = @prefix
    end
  end

  private

  def register(scopes = "mcp:read mcp:write")
    post "/oauth/register", as: :json, params: { client_name: "Example <script>", scope: scopes, redirect_uris: [ CALLBACK ] }
    assert_response :created
    response.parsed_body.fetch("client_id")
  end

  def sign_in
    get new_session_path
    login
    assert_redirected_to root_path
  end

  def login
    post session_path, params: { authenticity_token: csrf, email_address: @user.email_address, password: @password }
  end

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def consent
    id = css_select("input[name=consent_id]").first["value"]
    TestLogAudit.watch(:oauth_consent, id)
    { authenticity_token: csrf, consent_id: id, decision: "allow", membership_id: @editor.id }
  end

  def returned
    uri = URI.parse(response.headers.fetch("Location"))
    assert_equal "http://127.0.0.1:43210", uri.origin
    assert_equal "/callback", uri.path
    URI.decode_www_form(uri.query).to_h
  end
end
