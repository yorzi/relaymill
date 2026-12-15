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

  test "withdrawn topics keep their evidence and revocation link without offering draft or tracking actions" do
    record
    permission = MarketingPermission.sole
    consent = TrackingConsent.create!(marketing_permission: permission, recorded_by: @user, source: "Separate form",
      granted_at: 1.hour.ago, retain_until: 1.day.from_now)
    record(topic: "letters")
    %w[updates letters].each { |topic| @workspace.broadcasts.create!(name: topic, topic: topic, channel_type: "email") }
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "updates")))
    assert_no_difference([ "TrackingConsent.count", "MarketingPermission.count", "BroadcastRecipient.count" ]) { visit }
    assert_select "button", text: "Add to updates", count: 0
    assert_select "button", text: "Add to letters"
    assert_select "dd", text: "Unsubscribed"
    assert_select ".tracking-permission summary", text: /Blocked by topic status/
    assert_select "button", text: "Revoke tracking consent"
    assert_select "input[name='tracking[source]']", count: 1
    assert_nil consent.reload.revoked_at
    @membership.update!(role: "viewer")
    visit
    assert_select "form", count: 0
    assert_select ".tracking-permission summary", text: /Blocked by topic status/
  end

  test "an old add button cannot select a changed address with separate valid permission" do
    draft = @workspace.broadcasts.create!(name: "Weekly", topic: "updates", channel_type: "email")
    record
    visit
    path = add_recipient_workspace_broadcast_path(@workspace, draft)
    old = @identity.reload.address_version
    fields = { contact_id: @contact.id, identity_id: @identity.id, authenticity_token: @token }
    @identity.update!(address: "replacement@example.test")
    record(address_version: @identity.address_version.to_s)
    assert_equal :permission_recorded, status
    assert_no_difference("BroadcastRecipient.count") do
      post path, params: fields.merge(address_version: old)
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: /address has changed/
      assert_empty draft.broadcast_recipients
      post path, params: fields
      assert_response :bad_request
    end
    visit
    version = css_select("form[action='#{path}'] input[name=address_version]").sole["value"]
    assert_equal @identity.address_version.to_s, version
    post path, params: fields.merge(address_version: version)
    assert_response :see_other
    assert_equal @identity.address_version, draft.broadcast_recipients.sole.address_version
  end

  test "a suppression or an existing selection never offers the contact again" do
    draft = @workspace.broadcasts.create!(name: "Updates", topic: "updates", channel_type: "email")
    record
    visit
    assert_select "button", text: "Add to Updates"
    draft.add_recipient!(contact_id: @contact.id, identity_id: @identity.id)
    visit
    assert_select "button", text: "Add to Updates", count: 0
    @workspace.broadcasts.create!(name: "Next", topic: "updates", channel_type: "email")
    AddressSuppression.create!(workspace: @workspace, channel_type: "email", address_digest: @identity.address_digest, reason: "manual")
    visit
    assert_select "dd", text: "Suppressed"
    assert_select "button", text: "Add to Next", count: 0
    assert_select "input[name='tracking[source]']", count: 0
    assert_equal @identity.id, draft.broadcast_recipients.sole.channel_identity_id
  end

  test "Chinese notices distinguish missing evidence, withdrawal and expired tracking" do
    @user.update!(locale: "zh-CN")
    visit
    assert_select "html[lang=zh-CN]"
    assert_select "h1", text: "主题许可"
    assert_select "p", text: "当前地址版本尚未记录订阅许可。"
    record(source: "")
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /订阅来源/
    record
    permission = MarketingPermission.sole
    path = record_tracking_workspace_contact_identity_permission_path(@workspace, @contact, @identity)
    post path, params: { tracking: { permission_id: permission.id, disclosed: "0" }, authenticity_token: @token }
    assert_response :unprocessable_content
    assert_select "details[open] summary", text: /打开与点击/
    TrackingConsent.create!(marketing_permission: permission, recorded_by: @user, source: "Separate form",
      granted_at: 1.hour.ago, retain_until: 1.hour.from_now)
    travel 2.hours do
      visit
      assert_select ".tracking-permission summary", text: /已到期/
      assert_select "button", text: "撤销跟踪许可"
    end
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "updates")))
    record
    assert_response :conflict
    assert_select "[role=alert]", text: /已退订/
    assert_select "dd", text: "已退订"
  end

  private

  def visit
    get workspace_contact_identity_permission_path(@workspace, @contact, @identity)
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
  end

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
