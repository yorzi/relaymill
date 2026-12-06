require_relative "../config/environment"
require "rails/test_help"

class BroadcastRecipientTest < ActiveSupport::TestCase
  setup do
    @workspace = Workspace.create!(name: "Test studio")
    @draft = @workspace.broadcasts.create!(name: "Product news", topic: "updates", channel_type: "email")
    @contact = @workspace.contacts.build
    @chosen = @contact.build_identity(channel_type: "email", address: "reader@example.test")
    @alternate = @contact.build_identity(channel_type: "email", address: "other@example.test")
    @contact.save!
    @operator = User.create!(email_address: "editor@example.test", password: SecureRandom.hex(16))
    grant(@alternate)
  end

  test "only an explicitly eligible identity enters the draft and retry preserves the selection" do
    assert_raises(Broadcast::InvalidRecipient) { select_recipient(@chosen) }
    assert_empty @draft.broadcast_recipients
    grant(@chosen)
    recipient = select_recipient(@chosen)
    assert_equal recipient, select_recipient(@chosen)
    assert_equal :permission_recorded, recipient.review.status
    assert_raises(Broadcast::InvalidRecipient) { select_recipient(@alternate) }
    assert_equal @chosen.id, @draft.broadcast_recipients.sole.channel_identity_id
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@chosen, topic: "updates")))
    assert_equal :unsubscribed, recipient.review.status
    assert_raises(Broadcast::InvalidRecipient) { select_recipient(@alternate) }
    assert_equal @chosen.id, recipient.reload.channel_identity_id
  end

  test "an address change, reversal or deletion never resolves an alternative" do
    grant(@chosen)
    recipient = select_recipient(@chosen)
    @chosen.update!(address: "new@example.test")
    assert_equal :address_changed, recipient.review.status
    @chosen.update!(address: "reader@example.test")
    grant(@chosen)
    assert_equal :address_changed, recipient.review.status
    @chosen.destroy!
    assert_equal :identity_removed, recipient.review.status
    assert_equal @chosen.id, recipient.reload.channel_identity_id
  end

  test "declines identities outside the draft workspace, contact or topic" do
    another = Workspace.create!(name: "Other studio")
    foreign = another.broadcasts.create!(name: "Other draft", topic: "updates", channel_type: "email")
    assert_raises(ActiveRecord::RecordNotFound) { foreign.add_recipient!(contact_id: @contact.id, identity_id: @alternate.id) }
    draft = @workspace.broadcasts.create!(name: "Events", topic: "events", channel_type: "email")
    assert_raises(Broadcast::InvalidRecipient) { draft.add_recipient!(contact_id: @contact.id, identity_id: @alternate.id) }
  end

  private

  def select_recipient(identity)
    @draft.add_recipient!(contact_id: @contact.id, identity_id: identity.id)
  end

  def grant(identity)
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(topic: "updates", address_version: identity.address_version, recorded_by: @operator,
      granted_at: 1.day.ago, source: "Synthetic signup")
  end
end

class BroadcastAccessTest < ActionDispatch::IntegrationTest
  test "draft reads and writes use the active workspace and current membership" do
    workspace = Workspace.create!(name: "Active")
    other = Workspace.create!(name: "Other")
    visible = workspace.broadcasts.create!(name: "Visible draft", topic: "news", channel_type: "email")
    hidden = other.broadcasts.create!(name: "Private draft", topic: "news", channel_type: "email")
    password = SecureRandom.hex(16)
    user = User.create!(email_address: "editor@example.test", password: password)
    membership = workspace.memberships.create!(user: user, role: "editor")
    get new_session_path
    token = css_select('meta[name="csrf-token"]').first["content"]
    post session_path, params: { email_address: user.email_address, password: password, authenticity_token: token }
    follow_redirect!
    token = css_select('meta[name="csrf-token"]').first["content"]

    get workspace_broadcasts_path(workspace)
    assert_select "a", text: "Visible draft"
    assert_select "a", text: "Private draft", count: 0
    get workspace_broadcast_path(workspace, hidden)
    assert_response :not_found
    membership.update!(role: "viewer")
    get workspace_broadcast_path(workspace, visible)
    assert_response :success
    assert_no_difference("Broadcast.count") do
      post workspace_broadcasts_path(workspace), params: { authenticity_token: token, broadcast: { name: "Denied", topic: "news" } }
    end
    assert_response :forbidden
    post add_recipient_workspace_broadcast_path(workspace, visible), params: { authenticity_token: token, contact_id: 1, identity_id: 1 }
    assert_response :forbidden
    membership.destroy!
    get workspace_broadcast_path(workspace, visible)
    assert_response :not_found
  end
end
