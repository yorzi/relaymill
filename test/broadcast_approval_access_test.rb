require_relative "../config/environment"
require "rails/test_help"

class BroadcastApprovalAccessTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Review studio")
    password = SecureRandom.hex(16)
    author = User.create!(email_address: "writer@example.test", password: password)
    @member = @workspace.memberships.create!(user: author, role: "editor")
    sender = @workspace.configure_ses!(region: "eu-west-1", from_address: "news@example.test",
      access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
    @draft = @workspace.broadcasts.create!(name: "Review", topic: "updates", channel_type: "email",
      subject: "Studio notes", body_markdown: "Synthetic content", channel_account: sender)
    contact = @workspace.contacts.build(name: "Example reader")
    identity = contact.build_identity(channel_type: "email", address: "reader@example.test")
    contact.save!
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(topic: "updates", address_version: 1, granted_at: 1.day.ago,
      source: "Synthetic form", recorded_by: author)
    @draft.add_recipient!(contact_id: contact.id, identity_id: identity.id)
    @approval = BroadcastApproval.submit!(@draft, author)
    @path = workspace_broadcast_approval_path(@workspace, @draft, @approval)
    get @path
    assert_redirected_to new_session_path
    follow_redirect!
    csrf = css_select('meta[name="csrf-token"]').first["content"]
    post session_path, params: { email_address: author.email_address, password: password, authenticity_token: csrf }
    assert_redirected_to @path
    follow_redirect!
    @token = css_select('meta[name="csrf-token"]').first["content"]
  end

  test "preview renders the specific workspace identity as escaped text without changing delivery or audience" do
    contact = @workspace.contacts.sole
    alternate = contact.build_identity(channel_type: "email", address: "alternate@example.test")
    contact.save!
    @draft.update!(subject: "Hi {{ contact.name }}", body_markdown: "<b>{{ contact.email }}</b>")
    preview = workspace_broadcast_preview_path(@workspace, @draft)
    assert_no_difference [ "Delivery.count", "BroadcastRecipient.count", "BroadcastApproval.count" ] do
      get preview, params: { identity_id: alternate.id }
      assert_response :success
      assert_select ".mail-body", text: "<b>alternate@example.test</b>"
      assert_select ".mail-body b", count: 0
    end
    other = Workspace.create!(name: "Other")
    outsider = other.contacts.build(name: "Other reader")
    identity = outsider.build_identity(channel_type: "email", address: "other@example.test")
    outsider.save!
    get preview, params: { identity_id: identity.id }
    assert_response :not_found
    contact.update!(name: nil)
    get preview, params: { identity_id: alternate.id }
    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /contact.name/
  end

  test "only an explicitly authorized member can approve the reviewed request" do
    assert_select "details[open]", text: /Synthetic content/
    attempt = approve_workspace_broadcast_approval_path(@workspace, @draft, @approval)
    post attempt, params: { authenticity_token: @token, approver: true }
    assert_response :forbidden
    assert_equal "pending", @approval.reload.status
    other = Workspace.create!(name: "Other")
    get workspace_broadcast_approval_path(other, @draft, @approval)
    assert_response :not_found
    @member.update!(approver: true)
    post attempt, params: { authenticity_token: @token }
    assert_redirected_to @path
    assert_equal "approved", @approval.reload.status
    @draft.update!(subject: "Revised")
    post attempt, params: { authenticity_token: @token }
    assert_response :conflict
    assert_equal "superseded", @approval.reload.status
  end
end
