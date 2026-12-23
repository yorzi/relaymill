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

  test "reader language follows supported preferences by weight and then request order without writing" do
    preferences = {
      "zh-CN;q=1.0,en;q=0.4" => "zh-CN",
      "fr, zh-Hans-CN;q=0.9, en;q=0.5" => "zh-CN",
      "en-US;q=0.1, ZH-hans;q=0.7" => "zh-CN",
      "zh;q=0.5, en;q=0.5" => "zh-CN",
      "zh-CN;q=0.2, en-GB;q=0.9" => "en",
      "en;q=0.6, zh;q=0.6" => "en",
      "zh;q=0" => "en",
      "zh-Hans;Q=0, en-US;q=0.6" => "en",
      "zh-CN;q=1.2,en" => "en",
      "zh-Hant-TW, fr" => "en"
    }
    assert_no_difference([ "ContactTopicOptOut.count", "Suppression.count" ]) do
      preferences.each do |header, locale|
        get unsubscribe_path(token: @token), headers: { "Accept-Language" => header }
        assert_response :success
        assert_select "html[lang=?]", locale
        assert_select "input[name=locale][value=?]", locale
        assert_nil response.headers["Set-Cookie"]
      end
    end
  end

  test "reader language choice survives confirmation without changing the one-click scope" do
    headers = { "Accept-Language" => "fr, zh-CN;q=0.9, en;q=0.1" }
    get unsubscribe_path(token: @token, locale: "invalid"), headers: headers
    assert_select "html[lang=zh-CN] h1", text: "退订这个主题？"
    assert_no_difference("Suppression.count") do
      get css_select("a[lang=en]").sole["href"], headers: headers
      assert_select "html[lang=en] input[name=locale][value=en]"
    end
    assert_difference("Suppression.count", 1) do
      2.times do
        post unsubscribe_path, params: { token: @token, locale: "en", "List-Unsubscribe" => "One-Click" }, headers: headers
        assert_select "html[lang=en] h1", text: "You’re unsubscribed"
        assert_nil response.headers["Set-Cookie"]
      end
    end
    assert_equal "product-updates", Suppression.for_identity(@identity).sole.topic
    assert_not @identity.topic_opted_out?("events")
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
    assert_select "button[name=List-Unsubscribe]", count: 0
    assert_select "details:not([open]) button[name=unsubscribe_all]"
  end

  test "reopening a topic link and changing language are read-only until a separate all-email confirmation" do
    contact = @identity.contact
    second = contact.build_identity(channel_type: "email", address: "alternate@example.test")
    slack = contact.build_identity(channel_type: "slack", address: "member")
    contact.save!
    headers = { "Accept-Language" => "zh-CN,zh;q=0.9" }
    post unsubscribe_path(token: @token), params: { "List-Unsubscribe" => "One-Click", unsubscribe_all: "yes" }, headers: headers
    assert_select "html[lang=zh-CN] h1", text: "已退订这个主题"
    assert_select "code", text: "product-updates"
    assert_select "details:not([open]) button[name=unsubscribe_all]", text: "确认退订全部营销邮件"
    assert_not second.topic_opted_out?("product_updates")
    assert_no_difference([ "ContactTopicOptOut.count", "Suppression.count" ]) do
      get css_select("a[lang=en]").sole["href"], headers: headers
      assert_select "html[lang=en] h1", text: "You’re unsubscribed"
      assert_select "input[name=locale][value=en]"
      get unsubscribe_path(token: @token, locale: "invalid", unsubscribe_all: "yes")
      assert_select "html[lang=en] details summary"
      post unsubscribe_path(token: @token, unsubscribe_all: "yes")
      assert_response :bad_request
      post unsubscribe_path(token: @token), params: { "List-Unsubscribe" => "invalid", unsubscribe_all: "yes" }
      assert_response :bad_request
    end
    assert_difference([ "ContactTopicOptOut.count", "Suppression.count" ], 1) do
      2.times { post unsubscribe_path, params: { token: @token, unsubscribe_all: "yes", locale: "zh-CN" } }
    end
    assert_select "html[lang=zh-CN] h1", text: "已退订全部营销邮件"
    assert_select "dd", text: "全部主题"
    assert_select "form", count: 0
    assert_nil response.headers["Set-Cookie"]
    assert_includes response.headers["Cache-Control"], "no-store"
    refute_includes response.body, second.address
    later = contact.build_identity(channel_type: "email", address: "later@example.test")
    contact.save!
    assert second.topic_opted_out?("product_updates")
    assert later.topic_opted_out?("future")
    assert_not slack.topic_opted_out?("future")
    assert_equal [ "*", "product-updates" ], Suppression.for_identity(@identity).order(:topic).pluck(:topic)
    assert_empty Suppression.for_identity(second)
  end

  test "a different channel cannot request all email or be retargeted by changing language" do
    token = TopicUnsubscribe.issue(add_identity(@workspace, "feishu", "member"), topic: "news")
    get unsubscribe_path(token: token, locale: "zh-CN")
    assert_select "dd", text: "飞书"
    assert_select "details", count: 0
    assert_no_difference([ "ContactTopicOptOut.count", "Suppression.count" ]) do
      post unsubscribe_path(token: token), params: { locale: "en", channel_type: "email", unsubscribe_all: "yes" }
      assert_response :bad_request
    end
    one_click(token)
    assert_select "form", count: 0
    assert_not @identity.topic_opted_out?("news")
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
    assert_select ".scope", text: /only the email address/
    assert_no_difference("ContactTopicOptOut.count") do
      post unsubscribe_path(token: legacy), params: { unsubscribe_all: "yes", locale: "zh-CN" }
    end
    assert_select ".scope", text: "此选择仅适用于收到原邮件的邮箱。"
    assert @identity.topic_opted_out?("other")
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
