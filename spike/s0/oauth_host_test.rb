# frozen_string_literal: true

require_relative "app"
require_relative "oauth_test_helper"
require "minitest/autorun"

class OAuthHostTest < Minitest::Test
  def setup
    @password = SecureRandom.urlsafe_base64
    @user = S0::User.create!(email: "#{SecureRandom.uuid}@example.test", password: @password)
    @workspace = S0::Workspace.create!(name: "S0 owner")
    @membership = S0::Membership.create!(user: @user, workspace: @workspace)
    @browser = S0::OAuthTestClient.new
    @client = @browser.register!(scopes: S0::SCOPES)
    @verifier = SecureRandom.urlsafe_base64(48)
  end

  def sign_in
    @browser.login!(email: @user.email, password: @password)
  end

  def authorization_code
    @browser.authorize!(client: @client, workspace: @workspace, scopes: S0::SCOPES, verifier: @verifier)
  end

  def issue_token
    sign_in
    result = @browser.exchange(client: @client, code: authorization_code, verifier: @verifier)
    assert_equal 200, result.status
    JSON.parse(result.body).fetch("access_token")
  end

  def test_registration_creates_only_a_public_client
    assert_nil S0::Identity.resolve(@client)
    assert_nil Doorkeeper::AccessToken.find_by(application_id: Doorkeeper::Application.find_by!(uid: @client).id)
    assert_equal false, Doorkeeper::Application.find_by!(uid: @client).confidential?
    response = @browser.http.get("#{S0::ORIGIN}/.well-known/oauth-authorization-server")
    doc = JSON.parse(response.body)
    assert_equal S0::ORIGIN, doc.fetch("issuer")
    assert_equal ["S256"], doc.fetch("code_challenge_methods_supported")
    assert_equal "#{S0::ORIGIN}/oauth/register", doc.fetch("registration_endpoint")
    assert_equal 302, @browser.http.get("#{S0::ORIGIN}/oauth/authorize").status
    assert_equal "/login", URI(@browser.http.last_response.location).path
  end

  def test_rejects_unregistered_callback_before_consent
    sign_in
    issued = Doorkeeper::AccessGrant.count
    response = @browser.http.get("#{S0::ORIGIN}/oauth/authorize",
      resource: S0::RESOURCE, client_id: @client, response_type: "code",
      code_challenge_method: "S256", code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(@verifier), padding: false),
      redirect_uri: "http://127.0.0.1:43210/different", scope: "mcp:read")
    assert_equal 400, response.status
    assert_nil response["Location"]
    assert_equal issued, Doorkeeper::AccessGrant.count
  end

  def test_consent_denial_returns_registered_callback_and_state_without_a_grant
    sign_in
    state = SecureRandom.urlsafe_base64
    issued = Doorkeeper::AccessGrant.count
    response = @browser.http.get("#{S0::ORIGIN}/oauth/authorize",
      resource: S0::RESOURCE, client_id: @client, response_type: "code", state: state,
      code_challenge_method: "S256", code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(@verifier), padding: false),
      redirect_uri: S0::OAuthTestClient::CALLBACK, scope: "mcp:read")
    assert_equal 200, response.status
    form = Nokogiri::HTML(response.body)
    result = @browser.http.post("#{S0::ORIGIN}/oauth/authorize",
      decision: "deny", request_id: form.at_css("input[name=request_id]")["value"],
      authenticity_token: form.at_css("input[name=authenticity_token]")["value"])
    assert_equal 302, result.status
    callback = URI(result.location)
    fields = URI.decode_www_form(callback.query).to_h
    callback.query = nil
    assert_equal S0::OAuthTestClient::CALLBACK, callback.to_s
    assert_equal "access_denied", fields["error"]
    assert_equal state, fields["state"]
    assert_equal issued, Doorkeeper::AccessGrant.count
  end

  def test_exchange_requires_exact_callback_correct_pkce_and_matching_resource
    sign_in
    code = authorization_code
    issued = Doorkeeper::AccessToken.count
    redirect_error = @browser.http.post("#{S0::ORIGIN}/oauth/token", client_id: @client, code: code,
      grant_type: "authorization_code", redirect_uri: "http://127.0.0.1:43210/different",
      code_verifier: @verifier, resource: S0::RESOURCE)
    assert_equal 400, redirect_error.status
    assert_equal "invalid_grant", JSON.parse(redirect_error.body).fetch("error")
    wrong_proof = @browser.exchange(client: @client, code: code, verifier: SecureRandom.urlsafe_base64(48))
    assert_equal 400, wrong_proof.status
    assert_equal "invalid_grant", JSON.parse(wrong_proof.body).fetch("error")
    wrong_target = @browser.exchange(client: @client, code: code, verifier: @verifier,
      resource: "#{S0::ORIGIN}/another-resource")
    assert_equal 400, wrong_target.status
    assert_equal "invalid_target", JSON.parse(wrong_target.body).fetch("error")
    assert_equal issued, Doorkeeper::AccessToken.count

    assert_equal 200, @browser.exchange(client: @client, code: code, verifier: @verifier).status
    assert_equal 400, @browser.exchange(client: @client, code: code, verifier: @verifier).status
  end

  def test_current_role_and_membership_restrict_both_types
    oauth = issue_token
    _, personal = S0::WorkspaceCredential.issue!(user: @user, workspace: @workspace, scopes: S0::SCOPES)
    @membership.update!(role: "viewer")
    [oauth, personal].each { |token| assert_equal ["mcp:read"], S0::Identity.resolve(token).scopes }
    @membership.destroy!
    [oauth, personal].each { |token| assert_nil S0::Identity.resolve(token) }
  end

  def test_expired_credentials_and_tokens_for_another_resource_are_rejected
    oauth = issue_token
    token = Doorkeeper::AccessToken.by_token(oauth)
    token.update!(resource: "#{S0::ORIGIN}/elsewhere")
    assert_nil S0::Identity.resolve(oauth)
    token.update!(resource: S0::RESOURCE, created_at: 1.hour.ago)
    assert_nil S0::Identity.resolve(oauth)
    _, personal = S0::WorkspaceCredential.issue!(user: @user, workspace: @workspace,
      scopes: ["mcp:read"], expires_at: 1.minute.ago)
    assert_nil S0::Identity.resolve(personal)
  end

  def test_rejoining_does_not_restore_old_credentials_or_authorization_codes
    oauth = issue_token
    _, personal = S0::WorkspaceCredential.issue!(user: @user, workspace: @workspace, scopes: S0::SCOPES)
    unredeemed_code = authorization_code
    @membership.destroy!
    S0::Membership.create!(user: @user, workspace: @workspace)

    [personal, oauth].each { |token| assert_nil S0::Identity.resolve(token) }
    refused = @browser.exchange(client: @client, code: unredeemed_code, verifier: @verifier)
    assert_equal 400, refused.status
    assert_equal "invalid_grant", JSON.parse(refused.body).fetch("error")

    _, new_personal = S0::WorkspaceCredential.issue!(user: @user, workspace: @workspace, scopes: S0::SCOPES)
    [new_personal, issue_token].each { |token| assert_equal @workspace.id, S0::Identity.resolve(token).workspace_id }
  end
end
