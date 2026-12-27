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
    assert_select ".topic-opt-outs li span", text: "Updates"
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

  test "looks up a secondary email beyond the first page without changing consent or logging the request" do
    create_contact("email", "primary@example.test")
    contact = @workspace.contacts.sole
    address = "secondary-#{SecureRandom.hex(7)}@example.test"
    TestLogAudit.watch("contact lookup", address, address.upcase)
    attach_identity(contact, "email", address)
    identity = contact.channel_identities.order(:id).last
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "news")))
    @workspace.contacts.insert_all!(50.times.map { |n| { name: "Recent #{n}", external_id: "recent-#{n}" } })
    get workspace_contacts_path(@workspace)
    assert_select ".contact-directory li", count: 50
    assert_select "a[href=?]", workspace_contact_path(@workspace, contact), count: 0
    assert_select "form[method=post][action=?][role=search][autocomplete=off][aria-label=?]", lookup_workspace_contacts_path(@workspace), "Find contact"
    assert_select "meta[name='turbo-cache-control'][content=no-cache]"
    assert_no_difference([ "Contact.count", "ChannelIdentity.count", "MarketingPermission.count", "Suppression.count", "Delivery.count" ]) do
      lookup("email", "  #{address.upcase} ")
    end
    assert_response :see_other
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_redirected_to workspace_contact_path(@workspace, contact, anchor: identity.lookup_anchor)
    follow_redirect!
    assert_select "##{identity.lookup_anchor} dd", text: address
    assert_select "##{identity.lookup_anchor} .topic-opt-outs li span", text: "News"
    refute identity.reload.subscribed?
  end

  test "withdrawals keep exact topic keys when labels match and hide old address-only choices" do
    create_contact("email", "primary@example.test")
    contact = @workspace.contacts.sole
    attach_identity(contact, "email", "older@example.test")
    identity = contact.channel_identities.order(:id).last
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "address-only"))
    TopicUnsubscribe.record!(target.except("contact_id"))
    topics = %w[product-updates product_updates] + [ "x" * 80 ]
    topics.each { |topic| TopicUnsubscribe.record!(target.merge("topic" => topic)) }
    identity.update!(address: "replacement@example.test")
    TopicUnsubscribe.record!(target.merge("topic" => TopicUnsubscribe::ALL_TOPICS))

    @membership.user.update!(locale: "zh-CN")
    get workspace_contact_path(@workspace, contact)
    assert_response :success
    assert_select "##{identity.lookup_anchor} .topic-opt-outs" do
      assert_select "li span", text: "Product updates", count: 2
      assert_select "li", text: "全部营销邮件"
      assert_select "li code", count: topics.size
      topics.each { |topic| assert_select "li code", text: topic }
    end
    refute_includes response.body, "address-only"
  end

  test "viewers can distinguish email opt-out scopes even when the topic labels match" do
    create_contact("email", "primary@example.test")
    contact = @workspace.contacts.sole
    attach_identity(contact, "email", "other@example.test")
    attach_identity(contact, "phone", "+12025550122")
    first, second, phone = contact.channel_identities.order(:id)
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(first, topic: "product-updates"))
    TopicUnsubscribe.record!(target.except("contact_id"))
    TopicUnsubscribe.record!(target)
    address = target.except("contact_id")
    TopicUnsubscribe.record!(address.merge("topic" => "product_updates"))
    TopicUnsubscribe.record!(address.merge("topic" => TopicUnsubscribe::ALL_TOPICS))
    assert_equal [ "*", "product-updates", "product_updates" ], contact.topic_opt_outs.fetch(first.address_digest)

    @membership.update!(role: "viewer")
    [ [ "en", "All email addresses for this contact", "Recorded for this address only", "All marketing email" ],
      [ "zh-CN", "此联系人的所有邮箱", "仅为此地址登记", "全部营销邮件" ] ].each do |locale, shared, local, all|
      @membership.user.update!(locale: locale)
      get workspace_contact_path(@workspace, contact)
      assert_response :success
      assert_select "main form", count: 0
      assert_select "##{phone.lookup_anchor} .topic-opt-outs", count: 0
      [ first, second ].each do |identity|
        assert_select "h3##{identity.lookup_anchor}-contact", text: shared
        assert_select "ul[aria-labelledby=?]", "#{identity.lookup_anchor}-contact" do
          assert_select "li", count: 1
          assert_select "code", text: "product-updates"
        end
      end
      assert_select "h3##{second.lookup_anchor}-address", count: 0
      assert_select "h3##{first.lookup_anchor}-address", text: local
      assert_select "ul[aria-labelledby=?]", "#{first.lookup_anchor}-address" do
        assert_select "li", count: 2
        assert_select "li", text: all
        assert_select "code", text: "product_updates"
      end
    end
  end

  test "a viewer sees only contact withdrawals after an address change" do
    create_contact("email", "original@example.test")
    contact = @workspace.contacts.sole
    identity = contact.channel_identities.sole
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "news"))
    TopicUnsubscribe.record!(target.except("contact_id"))
    TopicUnsubscribe.record!(target.merge("topic" => TopicUnsubscribe::ALL_TOPICS))
    @membership.update!(role: "viewer")
    get workspace_contact_path(@workspace, contact)
    assert_select ".topic-opt-outs h3", count: 2
    assert_select ".topic-opt-outs code", text: "news"

    identity.update!(address: "replacement@example.test")
    get workspace_contact_path(@workspace, contact)
    assert_response :success
    assert_select ".topic-opt-outs h3", text: "All email addresses for this contact", count: 1
    assert_select ".topic-opt-outs ul", count: 1
    assert_select ".topic-opt-outs li", text: "All marketing email"
    assert_select ".topic-opt-outs code, main form", count: 0
    assert_equal [ TopicUnsubscribe::ALL_TOPICS ], contact.reload.topic_opt_outs.fetch(identity.address_digest)
  end

  test "a saved lookup cannot highlight a replacement address" do
    create_contact("phone", "+12025550122")
    identity = @workspace.contacts.sole.channel_identities.sole
    lookup("phone", identity.address)
    assert_response :see_other
    anchor = URI.parse(response.location).fragment
    assert_equal identity.lookup_anchor, anchor
    identity.update!(address: "+12025550123")
    follow_redirect!
    assert_select "##{anchor}", count: 0
    assert_select "##{identity.lookup_anchor} dd", text: identity.address
    lookup("phone", "+12025550122")
    assert_redirected_to workspace_contacts_path(@workspace)
  end

  test "scopes exact lookup to the current membership, workspace and channel" do
    id = "Member-#{SecureRandom.hex(6)}"
    TestLogAudit.watch("account lookup", id, id.downcase)
    create_contact("feishu", id)
    created = @workspace.contacts.sole
    create_contact("slack", id)
    hidden = @other.contacts.build(name: "Hidden")
    hidden.build_identity(channel_type: "wecom", address: id)
    hidden.save!
    @membership.user.update!(locale: "zh-CN")
    @membership.update!(role: "viewer")
    get workspace_contacts_path(@workspace)
    assert_select "input[value='查找联系人']"
    assert_select "input[value='创建联系人']", count: 0
    lookup("feishu", id)
    assert_redirected_to workspace_contact_path(@workspace, created, anchor: created.channel_identities.sole.lookup_anchor)
    [ [ "wecom", id ], [ "slack", id.downcase ], [ "slack", id.first(8) ] ].each do |channel, query|
      lookup(channel, query)
      assert_redirected_to workspace_contacts_path(@workspace)
      follow_redirect!
      assert_select "#lookup-result", text: /未找到/
      assert_select "#lookup_channel_type option[selected]", text: ChannelIdentity::CHANNELS.fetch(channel)
      refute_includes response.body, query
      refute_includes response.body, hidden.name
    end
    lookup("wecom", id, workspace: @other)
    assert_response :not_found
    @membership.destroy!
    lookup("slack", id)
    assert_response :not_found
  end

  test "rejects malformed lookups and never takes an address from the URL" do
    create_contact("email", "lookup@example.test")
    path = lookup_workspace_contacts_path(@workspace)
    [ [ "fax", "value" ], [ "email", [ "one" ] ], [ "slack", "   " ], [ "wecom", "a" * 321 ] ].each do |channel, value|
      lookup(channel, value)
      assert_response :bad_request
    end
    post "#{path}?lookup[channel_type]=email", params: { authenticity_token: @token, lookup: { address: "lookup@example.test" } }
    assert_response :bad_request
  end

  private

  def lookup(channel, address, workspace: @workspace)
    post lookup_workspace_contacts_path(workspace), params: { authenticity_token: @token, lookup: { channel_type: channel, address: address } }
  end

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
