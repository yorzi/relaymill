require_relative "../config/environment"
require "rails/test_help"

class TopicUnsubscribeTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Example Studio")
    @identity = add_identity(@workspace, "email", "reader@example.test")
    @token = TopicUnsubscribe.issue(@identity, topic: "product-updates")
  end

  test "anonymous landing page is read-only and the confirmation form carries the one-click action" do
    assert_no_difference("Suppression.count") { get unsubscribe_path(token: @token) }
    assert_response :success
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_nil response.headers["Set-Cookie"]
    assert_select "dd", text: "Product updates"
    assert_select "dd", text: "Email"
    assert_select "form[method=post][action=?]", unsubscribe_path
    assert_select "button[name=List-Unsubscribe][value=One-Click]"
    refute_includes response.body, @identity.address
  end

  test "one-click without cookies is idempotent and scoped to the original address, channel, topic and workspace" do
    second = add_identity(@workspace, "email", "other@example.test")
    slack = add_identity(@workspace, "slack", "reader@example.test")
    external = add_identity(Workspace.create!(name: "Another studio"), "email", "reader@example.test")
    assert_difference("Suppression.count", 1) { one_click(@token) }
    assert_response :success
    assert_nil response.headers["Set-Cookie"]
    assert_select "h1", text: "You’re unsubscribed"
    record = Suppression.for_identity(@identity).sole
    assert_equal "product-updates", record.topic
    original_time = record.updated_at
    assert_no_difference("Suppression.count") { one_click(@token) }
    assert_equal original_time, record.reload.updated_at
    [ second, slack, external ].each { |identity| assert_empty Suppression.for_identity(identity) }
    assert_empty Suppression.for_identity(@identity).where(topic: "events")
    assert @identity.reload.subscribed?
    get unsubscribe_path(token: @token)
    assert_select "button", count: 0
  end

  test "a link keeps its address scope after a change or recreation of the original contact" do
    @identity.update!(address: "replacement@example.test")
    one_click(@token)
    assert_response :success
    assert_empty Suppression.for_identity(@identity)
    restored = add_identity(@workspace, "email", "READER@example.test")
    assert_equal "product-updates", Suppression.for_identity(restored).sole.topic
  end

  test "invalid tokens and query-only confirmation cannot write and target overrides are ignored" do
    assert_no_difference("Suppression.count") do
      one_click(@token.reverse)
      assert_response :not_found
      post unsubscribe_path(token: @token, "List-Unsubscribe" => "One-Click")
      assert_response :bad_request
      post unsubscribe_path(token: @token), params: { "List-Unsubscribe" => "wrong" }
      assert_response :bad_request
    end
    post unsubscribe_path(token: @token), params: { "List-Unsubscribe" => "One-Click", topic: "events", workspace_id: -1 }
    assert_equal "product-updates", Suppression.for_identity(@identity).sole.topic
  end

  test "unsubscribing applies to existing and later addresses on the original contact and channel" do
    contact = @identity.contact
    second = contact.build_identity(channel_type: "email", address: "alternate@example.test")
    slack = contact.build_identity(channel_type: "slack", address: "example-member")
    contact.save!
    assert_difference("ContactTopicOptOut.count", 1) { one_click(@token) }
    assert_no_difference("ContactTopicOptOut.count") { one_click(@token) }
    assert ContactTopicOptOut.for_identity(second).exists?(topic: "product-updates")
    refute ContactTopicOptOut.for_identity(slack).exists?
    later = contact.build_identity(channel_type: "email", address: "later@example.test")
    contact.save!
    get unsubscribe_path(token: TopicUnsubscribe.issue(later, topic: "product-updates"))
    assert_select "h1", text: "You’re unsubscribed"
    assert_equal [ "product-updates" ], contact.topic_opt_outs.fetch(later.address_digest)
    assert_empty contact.topic_opt_outs.fetch(slack.address_digest)
  end

  test "only an explicit all-email choice extends withdrawal across this workspace's topics" do
    assert_no_difference("Suppression.count") { get unsubscribe_path(token: @token) }
    assert_select "button[name=unsubscribe_all]"
    post unsubscribe_path(token: @token), params: { unsubscribe_all: "yes" }
    assert_response :success
    assert @identity.topic_opted_out?("events")
    assert @identity.topic_opted_out?("product-updates")
    assert_not add_identity(Workspace.create!(name: "Other"), "email", @identity.address).topic_opted_out?("events")
    assert_not add_identity(@workspace, "slack", @identity.address).topic_opted_out?("events")
    get unsubscribe_path(token: @token)
    assert_select "button", count: 0
  end

  test "updating subscription preserves the text digest used by raw SQLite backup checks" do
    original = @identity.reload.address_digest
    @identity.update!(subscribed: true)
    assert_equal original, @identity.address_digest
    assert_equal Encoding::UTF_8, @identity.address_digest.encoding
    assert_equal @identity.address_digest, @identity.reload.address_digest
  end

  test "address-only legacy links retain their original scope" do
    payload = TopicUnsubscribe.resolve(@token).except("contact_id")
    legacy = TopicUnsubscribe.send(:encryptor).encrypt_and_sign(payload, purpose: TopicUnsubscribe::PURPOSE)
    assert_no_difference("ContactTopicOptOut.count") { one_click(legacy) }
    assert_response :success
    assert_equal payload.fetch("topic"), Suppression.for_identity(@identity).sole.topic
  end

  private

  def add_identity(workspace, channel, address)
    contact = workspace.contacts.build
    identity = contact.build_identity(channel_type: channel, address: address)
    identity.subscribed = true
    contact.save!
    identity
  end

  def one_click(token)
    post unsubscribe_path(token: token), params: { "List-Unsubscribe" => "One-Click" }
  end
end
