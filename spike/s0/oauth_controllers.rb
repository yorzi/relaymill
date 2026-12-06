# frozen_string_literal: true

module S0
  class SessionsController < ActionController::Base
    protect_from_forgery with: :exception
    prepend_view_path File.join(__dir__, "views")

    def new
      render template: "login", layout: false
    end

    def create
      user = User.find_by(email: params[:email])
      return head :unauthorized unless user&.authenticate(params[:password].to_s)

      destination = session[:return_to] || "/login"
      reset_session
      session[:user_id] = user.id
      redirect_to destination
    end
  end

  class ClientsController < ActionController::API
    def metadata
      render json: {
        issuer: ORIGIN,
        authorization_endpoint: "#{ORIGIN}/oauth/authorize",
        token_endpoint: "#{ORIGIN}/oauth/token",
        registration_endpoint: "#{ORIGIN}/oauth/register",
        revocation_endpoint: "#{ORIGIN}/oauth/revoke",
        response_types_supported: ["code"],
        grant_types_supported: ["authorization_code"],
        code_challenge_methods_supported: ["S256"],
        token_endpoint_auth_methods_supported: ["none"],
        scopes_supported: SCOPES
      }
    end

    def create
      response.set_header("Cache-Control", "no-store")
      return head :unsupported_media_type unless request.media_type == "application/json"
      redirects = params[:redirect_uris]
      unless redirects.is_a?(Array) && redirects.size.between?(1, 8) && redirects.all? { |url| valid_callback?(url) }
        return render json: { error: "invalid_redirect_uri" }, status: :bad_request
      end
      scopes = params.fetch(:scope, "mcp:read").to_s.split
      unless params.fetch(:token_endpoint_auth_method, "none") == "none" &&
          params.fetch(:grant_types, ["authorization_code"]) == ["authorization_code"] &&
          params.fetch(:response_types, ["code"]) == ["code"] &&
          scopes.any? && (scopes - SCOPES).empty?
        return render json: { error: "invalid_client_metadata" }, status: :bad_request
      end

      client = Doorkeeper::Application.create!(name: params[:client_name].presence || "S0 local client",
        confidential: false, redirect_uri: redirects.join("\n"), scopes: scopes.join(" "))
      render json: { client_id: client.uid, client_name: client.name, redirect_uris: redirects,
        token_endpoint_auth_method: "none", grant_types: ["authorization_code"], response_types: ["code"],
        scope: client.scopes.to_s }, status: :created
    end

    private

    # The local qualification accepts loopback callbacks only.
    def valid_callback?(value)
      return false unless value.is_a?(String) && value.bytesize <= 1024 && !value.match?(/[[:space:]]/)
      uri = URI.parse(value)
      uri.is_a?(URI::HTTP) && uri.scheme == "http" && uri.host == "127.0.0.1" &&
        !uri.userinfo && !uri.fragment && uri.path.start_with?("/")
    rescue URI::InvalidURIError
      false
    end
  end

  class AuthorizationsController < Doorkeeper::AuthorizationsController
    prepend_view_path File.join(__dir__, "views")
    FIELDS = %i[client_id response_type redirect_uri scope state code_challenge code_challenge_method resource].freeze

    def new
      return render_target_error unless params[:resource] == RESOURCE
      return render_invalid_request unless /\A[A-Za-z0-9_-]{43}\z/.match?(params[:code_challenge].to_s)
      client = Doorkeeper::Application.find_by(uid: params[:client_id])
      return render_invalid_request unless client && client.redirect_uri.split.include?(params[:redirect_uri])
      super
    end

    def create
      pending = session.delete(:consent)
      return render_invalid_request unless pending && params[:request_id] == pending["request_id"]
      @consented_params = ActionController::Parameters.new(pending.fetch("request")).permit(*FIELDS)
      return destroy if params[:decision] == "deny"
      return head :forbidden unless params[:decision] == "allow"

      membership = current_resource_owner.memberships.find_by(workspace_id: params[:workspace_id])
      requested = @consented_params.fetch(:scope, "mcp:read").split
      return head :forbidden unless membership && (requested - membership.allowed_scopes).empty?

      @consented_params[:workspace_id] = membership.workspace_id
      @consented_params[:membership_id] = membership.id
      super
    end

    private

    def pre_auth_params
      @consented_params || params.permit(*FIELDS)
    end

    def render_success
      @request_id = SecureRandom.urlsafe_base64
      session[:consent] = { request_id: @request_id, request: params.permit(*FIELDS).to_h }
      @client_name = pre_auth.client.application.name
      @scopes = pre_auth.scopes.to_s
      @memberships = current_resource_owner.memberships.includes(:workspace)
      render template: "consent", layout: false
    end

    def render_error_response(error_response)
      render json: error_response.body, status: :bad_request
    end

    def render_target_error
      render json: { error: "invalid_target" }, status: :bad_request
    end

    def render_invalid_request
      render json: { error: "invalid_request" }, status: :bad_request
    end
  end

  class TokensController < Doorkeeper::TokensController
    def create
      unless /\A[A-Za-z0-9._~-]{43,128}\z/.match?(params[:code_verifier].to_s)
        return render json: { error: "invalid_grant" }, status: :bad_request
      end
      grant = Doorkeeper::AccessGrant.by_token(params[:code].to_s)
      unless params[:resource] == RESOURCE && (!grant || grant.resource == params[:resource])
        return render json: { error: "invalid_target" }, status: :bad_request
      end
      if grant && grant.redirect_uri != params[:redirect_uri]
        return render json: { error: "invalid_grant" }, status: :bad_request
      end
      super
    end
  end
end
