require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"

class ContactsFlowTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "First")
    @other = Workspace.create!(name: "Second")
    password = SecureRandom.hex(16)
    user = User.create!(email_address: "editor@example.test", password: password)
    @membership = @workspace.memberships.create!(user: user, role: "editor")
    get new_session_path
    token = css_select('meta[name="csrf-token"]').first["content"]
    post session_path, params: { email_address: user.email_address, password: password, authenticity_token: token }
    follow_redirect!
    @token = css_select('meta[name="csrf-token"]').first["content"]
  end

  test "creates email-free Feishu and WeCom contacts with no marketing subscription" do
    %w[feishu wecom].each do |channel|
      create_contact(channel, "member-42")
      contact = @workspace.contacts.order(:id).last
      assert_redirected_to workspace_contact_path(@workspace, contact)
      follow_redirect!
      assert_select "dd", text: "member-42"
      assert_nil contact.email
      refute contact.channel_identities.sole.subscribed?
    end
    get workspace_contacts_path(@workspace)
    assert_select "li a", count: 2
  end

  test "normalizes encrypted email and rolls back duplicate or invalid contact creation" do
    create_contact("email", "  Synthetic@Example.TEST ")
    contact = @workspace.contacts.sole
    identity = contact.channel_identities.sole
    assert_equal "example.test", contact.email_domain
    assert_equal "synthetic@example.test", contact.email
    assert_equal contact, @workspace.contacts.find_by!(email: contact.email)
    assert_equal contact.email, identity.address
    refute_includes contact.ciphertext_for(:email), contact.email
    refute_includes identity.ciphertext_for(:address), contact.email
    assert_match(/\A[0-9a-f]{64}\z/, identity.address_digest)
    [ [ "email", contact.email.upcase ], [ "phone", "bad" ], [ "other", "x" ] ].each do |kind, address|
      assert_no_difference([ "Contact.count", "ChannelIdentity.count" ]) { create_contact(kind, address) }
      assert_response :unprocessable_content
    end
  end

  test "isolates workspace records and rechecks live membership" do
    hidden = @other.contacts.build(name: "Private fixture")
    hidden.build_identity(channel_type: "slack", address: "U12345")
    hidden.save!
    create_contact("slack", "U12345")
    assert_response :redirect
    refute_equal hidden.channel_identities.sole.address_digest, @workspace.contacts.sole.channel_identities.sole.address_digest
    get workspace_contact_path(@workspace, hidden)
    assert_response :not_found
    get workspace_contacts_path(@other)
    assert_response :not_found
    get workspace_contacts_path(@workspace)
    refute_includes response.body, hidden.name
    @membership.update!(role: "viewer")
    get workspace_contact_path(@workspace, @workspace.contacts.sole)
    assert_response :success
    assert_no_difference("Contact.count") { create_contact("wecom", "viewer-input") }
    assert_response :forbidden
    @membership.destroy!
    get workspace_contacts_path(@workspace)
    assert_response :not_found
  end

  test "database rejects an identity referencing a contact in another workspace" do
    create_contact("feishu", "synthetic")
    identity = ChannelIdentity.sole
    assert_raises(ActiveRecord::InvalidForeignKey) { identity.update_column(:workspace_id, @other.id) }
  end

  test "attaches email and Slack to an existing contact and preserves the first email" do
    create_contact("feishu", "original")
    contact = @workspace.contacts.sole
    [ [ "email", " First@Example.TEST " ], [ "slack", "U123" ], [ "email", "extra@another.test" ] ].each do |type, address|
      assert_difference("ChannelIdentity.count", 1) { attach_identity(contact, type, address) }
      assert_redirected_to workspace_contact_path(@workspace, contact)
    end
    follow_redirect!
    assert_select "dd", count: 4
    assert_equal [ "original", "first@example.test", "U123", "extra@another.test" ], contact.channel_identities.order(:id).map(&:address)
    assert_equal "first@example.test", contact.reload.email
    assert_equal "example.test", contact.email_domain
    refute contact.channel_identities.exists?(subscribed: true)
  end

  test "rejects conflicting or invalid identities without setting the contact email" do
    create_contact("email", "taken@example.test")
    create_contact("wecom", "original")
    contact = @workspace.contacts.order(:id).last
    [ "TAKEN@example.test", "invalid" ].each do |address|
      assert_no_difference("ChannelIdentity.count") { attach_identity(contact, "email", address) }
      assert_response :unprocessable_content
      assert_select "dd", count: 1, text: "original"
      assert_nil contact.reload.email
      assert_nil contact.email_domain
    end
  end

  test "scopes identity writes to an active editor and a contact in the selected workspace" do
    create_contact("wecom", "original")
    contact = @workspace.contacts.sole
    other_contact = @other.contacts.create!(external_id: "other-contact")
    assert_no_difference("ChannelIdentity.count") { attach_identity(other_contact, "slack", "U124") }
    assert_response :not_found
    @membership.update!(role: "viewer")
    get workspace_contact_path(@workspace, contact)
    assert_select "input[value='Add channel identity']", count: 0
    assert_no_difference("ChannelIdentity.count") { attach_identity(contact, "slack", "U124") }
    assert_response :forbidden
    @membership.destroy!
    assert_no_difference("ChannelIdentity.count") { attach_identity(contact, "slack", "U124") }
    assert_response :not_found
  end

  test "edits a profile and segment membership without altering channel consent or commerce facts" do
    create_contact("email", "reader@example.test")
    contact = @workspace.contacts.sole
    contact.update!(tags: [ "Older" ], custom_attributes: { "plan" => "team", "order_status" => "paid" })
    identity = contact.channel_identities.sole
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "updates")))
    before = identity.reload.attributes
    segment = @workspace.segments.create!(name: "New readers", predicate: { "op" => "AND", "rules" => [
      { "field" => "contacts.locale", "operator" => "eq", "value" => "zh-CN" },
      { "field" => "contacts.tags", "operator" => "contains", "value" => "成都, 周报" }
    ] })
    assert_equal 0, segment.preview[:count]
    revision = profile_revision(contact)
    assert_select "textarea", text: /Older/
    name = SecureRandom.hex(16)
    tag = SecureRandom.hex(16)
    TestLogAudit.watch(:contact_profile, name, tag, revision)
    assert_no_difference([ "Delivery.count", "ChannelIdentity.count", "MarketingPermission.count", "Suppression.count" ]) do
      edit_profile(contact, revision, name: "  #{name} ", tags: " 成都, 周报 \r\n\n#{tag}\n#{tag}\n")
    end
    assert_redirected_to workspace_contact_path(@workspace, contact)
    follow_redirect!
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "[role=status]", text: "Contact updated."
    assert_select "h1", text: name
    assert_select ".contact-tags li", text: "成都, 周报"
    assert_select ".topic-opt-outs li", text: "Updates"
    assert_equal [ name, "zh-CN", [ "成都, 周报", tag ] ], contact.reload.values_at(:name, :locale, :tags)
    assert_equal({ "plan" => "team", "order_status" => "paid" }, contact.custom_attributes)
    assert_equal before, identity.reload.attributes
    assert_equal [ contact.id ], segment.preview[:samples].pluck(:id)
    edit_profile(contact, profile_revision(contact), name: "", tags: "")
    assert_response :see_other
    assert_nil contact.reload.name
    assert_equal [], contact.tags
    assert_equal 0, segment.preview[:count]
  end

  test "rejects stale edits and unexpected identity, consent and custom fields" do
    create_contact("slack", "U123")
    contact = @workspace.contacts.sole
    revision = profile_revision(contact)
    %i[email address channel_type workspace_id subscribed custom_attributes external_id].each do |key|
      edit_profile(contact, revision, key => "wrong")
      assert_response :bad_request
    end
    edit_profile(contact, revision, tags: [ "malformed" ])
    assert_response :bad_request
    assert_equal "Synthetic", contact.reload.name
    edit_profile(contact, revision, locale: "invalid", name: "Attempt")
    assert_response :unprocessable_content
    assert_select "input[name='contact[name]'][value='Attempt']"
    assert_equal revision, css_select("input[name='contact[revision]']").sole["value"]
    assert_select "[role=alert]"
    edit_profile(contact, revision, name: "x" * 256)
    assert_response :unprocessable_content
    assert_equal "Synthetic", contact.reload.name
    edit_profile(contact, revision, name: "Winner")
    assert_response :see_other
    edit_profile(contact, revision, name: "Old draft")
    assert_response :conflict
    assert_select "[role=alert]"
    assert_select "input[name='contact[name]'][value='Winner']"
    assert_equal "Winner", contact.reload.name
    assert_nil contact.email
  end

  test "detects an intervening profile or connector write even with an identical timestamp" do
    travel_to Time.current do
      create_contact("email", "same-time@example.test")
      contact = @workspace.contacts.sole
      revision = profile_revision(contact)
      contact.update!(name: "New edit")
      edit_profile(contact, revision)
      assert_response :conflict
      assert_equal "New edit", contact.reload.name
      revision = profile_revision(contact)
      contact.update!(custom_attributes: { "subscription_status" => "canceled" })
      edit_profile(contact, revision)
      assert_response :conflict
      assert_equal "New edit", contact.reload.name
      assert_equal "canceled", contact.custom_attributes["subscription_status"]
    end
  end

  test "scopes edit access, saved changes and language to the current member" do
    @membership.user.update!(locale: "zh-CN")
    @membership.update!(role: "admin")
    contact = @workspace.contacts.create!(external_id: "local", name: "Local")
    hidden = @other.contacts.create!(external_id: "foreign", name: "Other reader")
    revision = profile_revision(contact)
    assert_select "html[lang=zh-CN]"
    assert_select "h1", text: "编辑联系人"
    get edit_workspace_contact_path(@workspace, hidden)
    assert_response :not_found
    edit_profile(hidden, revision)
    assert_response :not_found
    refute_includes response.body, hidden.name
    edit_profile(contact, revision, name: "<b>姓名</b>", tags: "<script>test</script>")
    follow_redirect!
    assert_select "html[lang=zh-CN]"
    assert_select "h1", text: "<b>姓名</b>"
    assert_select ".contact-tags script", count: 0
    @membership.update!(role: "viewer")
    get workspace_contact_path(@workspace, contact)
    assert_select "a[href=?]", edit_workspace_contact_path(@workspace, contact), count: 0
    get edit_workspace_contact_path(@workspace, contact)
    assert_response :forbidden
    edit_profile(contact, revision)
    assert_response :forbidden
    @membership.destroy!
    edit_profile(contact, revision)
    assert_response :not_found
    assert_equal "<b>姓名</b>", contact.reload.name
  end

  private

  def profile_revision(contact)
    get edit_workspace_contact_path(@workspace, contact)
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    css_select("input[name='contact[revision]']").sole["value"]
  end

  def edit_profile(contact, revision, **fields)
    patch workspace_contact_path(@workspace, contact), params: { authenticity_token: @token,
      contact: { name: "Revised", locale: "zh-CN", tags: "Reader", revision: revision }.merge(fields) }
  end

  def attach_identity(contact, type, address)
    post add_identity_workspace_contact_path(@workspace, contact), params: { authenticity_token: @token,
      identity: { channel_type: type, address: address, workspace_id: @other.id, subscribed: true } }
  end

  def create_contact(channel, address)
    post workspace_contacts_path(@workspace), params: { authenticity_token: @token,
      contact: { name: "Synthetic", locale: "en", channel_type: channel, address: address, subscribed: true } }
  end
end
