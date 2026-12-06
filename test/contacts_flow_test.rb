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

  private

  def create_contact(channel, address)
    post workspace_contacts_path(@workspace), params: { authenticity_token: @token,
      contact: { name: "Synthetic", locale: "en", channel_type: channel, address: address, subscribed: true } }
  end
end
