require_relative "../config/environment"
require "rails/test_help"

class MarketingPermissionsTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Studio")
    password = SecureRandom.hex(16)
    @user = User.create!(email_address: "editor@example.test", password: password)
    @membership = @workspace.memberships.create!(user: @user, role: "editor")
    @contact = @workspace.contacts.build
    @identity = @contact.build_identity(channel_type: "email", address: "first@example.test")
    @contact.save!
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: password, authenticity_token: csrf }
    follow_redirect!
    @token = csrf
  end

  test "records scoped evidence once and refuses to overwrite a recipient opt-out" do
    assert_equal :no_permission, status
    assert_difference("MarketingPermission.count", 1) { record }
    assert_response :redirect
    assert_equal :permission_recorded, status
    assert_equal :no_permission, status(topic: "events")
    permission = MarketingPermission.sole
    assert_equal @user, permission.recorded_by
    assert_equal "Signup form v2", permission.source
    refute_includes permission.ciphertext_for(:source), permission.source
    assert_no_difference("MarketingPermission.count") { record(source: "Different source") }
    assert_equal "Signup form v2", permission.reload.source
    token = TopicUnsubscribe.issue(@identity, topic: "updates")
    post unsubscribe_path(token: token), params: { "List-Unsubscribe" => "One-Click" }
    assert_equal :unsubscribed, status
    record
    assert_response :conflict
    assert_equal :unsubscribed, status
  end

  test "replaying prior evidence cannot turn an inactive identity back on" do
    record
    @identity.reload.update!(subscribed: false)
    assert_no_difference("MarketingPermission.count") { record }
    refute @identity.reload.subscribed?
    assert_equal :no_permission, status
  end

  test "a changed and restored address requires a fresh permission and old forms cannot record one" do
    record
    old = @identity.reload.address_version
    @identity.update!(address: "alternate@example.test")
    @identity.update!(address: "first@example.test")
    assert_equal old + 2, @identity.address_version
    assert_equal :address_changed, status(version: old)
    assert_equal :no_permission, status
    assert_no_difference("MarketingPermission.count") { record(address_version: old.to_s) }
    assert_response :conflict
  end

  test "rejects missing or future evidence, viewer writes and another workspace identity" do
    [ { source: "" }, { granted_at: 1.day.from_now.iso8601 }, { topic: "bad key" } ].each do |input|
      assert_no_difference("MarketingPermission.count") { record(**input) }
      assert_response :unprocessable_content
    end
    @membership.update!(role: "viewer")
    record
    assert_response :forbidden
    get workspace_contact_identity_permission_path(Workspace.create!(name: "Other"), @contact, @identity)
    assert_response :not_found
  end

  test "separate consent requires evidence, an explicit disclosure and an existing permission" do
    record
    permission = MarketingPermission.sole
    path = record_tracking_workspace_contact_identity_permission_path(@workspace, @contact, @identity)
    input = { permission_id: permission.id, source: "Separate form", granted_at: 1.minute.ago.iso8601,
      retain_until: 1.day.from_now.iso8601, disclosed: "1" }
    [ { source: "" }, { disclosed: "0" }, { retain_until: 1.day.ago.iso8601 }, { granted_at: 1.day.from_now.iso8601 } ].each do |invalid|
      post path, params: { tracking: input.merge(invalid), authenticity_token: @token }
      assert_response :unprocessable_content
    end
    assert_empty TrackingConsent.all
    post path, params: { tracking: input, authenticity_token: @token }
    assert_response :see_other
    consent = TrackingConsent.sole
    assert_equal @user, consent.recorded_by
    refute_includes consent.ciphertext_for(:source), consent.source
    follow_redirect!
    assert_select ".tracking-permission summary", text: /Consent recorded/
    post path, params: { tracking: input, authenticity_token: @token }
    assert_response :conflict
    revoke = revoke_tracking_workspace_contact_identity_permission_path(@workspace, @contact, @identity)
    fields = { permission_id: permission.id, reference: consent.reference, authenticity_token: @token }
    @membership.update!(role: "viewer")
    post revoke, params: fields
    assert_response :forbidden
    assert_nil consent.reload.revoked_at
    @membership.update!(role: "editor")
    post revoke, params: fields
    assert_response :see_other
    assert_equal @user, consent.reload.revoked_by
    post path, params: { tracking: input, authenticity_token: @token }
    assert_response :conflict
    assert_equal :permission_recorded, status
    assert_empty TrackingConsent.active_at(Time.current)
  end

  test "tracking cannot cross contacts, follow changed addresses or be recorded by viewers" do
    record
    permission = MarketingPermission.sole
    input = { permission_id: permission.id, source: "Separate form", granted_at: 1.minute.ago.iso8601,
      retain_until: 1.day.from_now.iso8601, disclosed: "1" }
    fields = { tracking: input, authenticity_token: @token }
    other = @workspace.contacts.create!(email: "other@example.test")
    post record_tracking_workspace_contact_identity_permission_path(@workspace, other, other.channel_identities.sole), params: fields
    assert_response :not_found
    path = record_tracking_workspace_contact_identity_permission_path(@workspace, @contact, @identity)
    @membership.update!(role: "viewer")
    post path, params: fields
    assert_response :forbidden
    @membership.update!(role: "editor")
    @identity.reload.update!(address: "updated@example.test")
    post path, params: fields
    assert_response :not_found
    assert_empty TrackingConsent.all
  end

  private

  def record(**changes)
    input = { address_version: @identity.address_version.to_s, topic: "updates", source: "Signup form v2", granted_at: 1.hour.ago.iso8601 }
    post workspace_contact_identity_permission_path(@workspace, @contact, @identity),
      params: { authenticity_token: @token, permission: input.merge(changes) }
  end

  def status(topic: "updates", version: @identity.address_version)
    @identity.reload.recipient_status(topic: topic, version: version)
  end

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end
end
