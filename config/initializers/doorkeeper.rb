# The host exposes its own routes. Registering a public client never grants
# a workspace membership or creates a token.
Doorkeeper.configure do
  orm :active_record
  grant_flows %w[authorization_code]
  force_pkce
  pkce_code_challenge_methods %w[S256]
  default_scopes :"mcp:read"
  optional_scopes :"mcp:write"
  enforce_configured_scopes
  force_ssl_in_redirect_uri { |uri| uri.host != "127.0.0.1" }
  custom_access_token_attributes %i[workspace_id membership_id resource broadcast_submission broadcast_scheduling]
  hash_token_secrets
  access_token_expires_in 900
end
