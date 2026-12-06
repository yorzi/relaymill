# frozen_string_literal: true

abort "Run the isolated S0 host with RAILS_ENV=test" unless ENV["RAILS_ENV"] == "test"

require "tmpdir"
require "securerandom"
require "rails"
require "action_controller/railtie"
require "active_record/railtie"
require "doorkeeper"

module S0
  PORT = Integer(ENV.fetch("RELAYMILL_S0_PORT", "9292"))
  raise ArgumentError, "Expected a local TCP port" unless PORT.between?(1, 65_535)
  ORIGIN = "http://127.0.0.1:#{PORT}".freeze
  RESOURCE = "#{ORIGIN}/mcp".freeze
  SCOPES = %w[mcp:read mcp:write].freeze
  TMP = Dir.mktmpdir("relaymill-s0-db-")
  at_exit { FileUtils.remove_entry(TMP) if File.directory?(TMP) }

  class App < Rails::Application
    config.load_defaults 8.1
    config.root = __dir__
    config.paths["config/database"] = File.join(__dir__, "oauth_database.yml")
    config.eager_load = false
    config.secret_key_base = SecureRandom.hex(64)
    config.session_store :cookie_store, key: "_relaymill_s0", same_site: :lax
    config.hosts = ["127.0.0.1"]
    config.logger = ActiveSupport::Logger.new(File::NULL)
    config.action_dispatch.show_exceptions = :none
    config.action_controller.allow_forgery_protection = true
    config.filter_parameters += %i[token secret code code_verifier password authorization]
  end
end

Doorkeeper.configure do
  orm :active_record
  grant_flows %w[authorization_code]
  force_pkce
  pkce_code_challenge_methods %w[S256]
  enforce_configured_scopes
  default_scopes :"mcp:read"
  optional_scopes :"mcp:write"
  hash_token_secrets
  access_token_expires_in 900
  custom_access_token_attributes %i[workspace_id membership_id resource]
  force_ssl_in_redirect_uri { |uri| uri.host != "127.0.0.1" }
  resource_owner_authenticator do
    S0::User.find_by(id: session[:user_id]) || begin
      session[:return_to] = request.fullpath if request.get?
      redirect_to "/login"
      nil
    end
  end
end

S0::App.initialize!
require_relative "oauth_models"
require_relative "oauth_controllers"
require_relative "mcp_endpoint"

S0::App.routes.draw do
  get "/login", to: "s0/sessions#new"
  post "/login", to: "s0/sessions#create"
  get "/.well-known/oauth-authorization-server", to: "s0/clients#metadata"
  post "/oauth/register", to: "s0/clients#create"
  get "/oauth/authorize", to: "s0/authorizations#new"
  post "/oauth/authorize", to: "s0/authorizations#create"
  post "/oauth/token", to: "s0/tokens#create"
  post "/oauth/revoke", to: "s0/tokens#revoke"
  get "/.well-known/oauth-protected-resource/mcp", to: S0::McpEndpoint.metadata
  match "/mcp", to: S0::McpEndpoint, via: %i[get post delete]
end

at_exit do
  ActiveRecord::Base.connection_pool.disconnect!
end
