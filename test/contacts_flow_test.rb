require_relative "../config/environment"
require "rails/test_help"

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

  private

  def attach_identity(contact, type, address)
    post add_identity_workspace_contact_path(@workspace, contact), params: { authenticity_token: @token,
      identity: { channel_type: type, address: address, workspace_id: @other.id, subscribed: true } }
  end

  def create_contact(channel, address)
    post workspace_contacts_path(@workspace), params: { authenticity_token: @token,
      contact: { name: "Synthetic", locale: "en", channel_type: channel, address: address, subscribed: true } }
  end
end
