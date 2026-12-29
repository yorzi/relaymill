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

  test "email permission shortcuts match the available sections as consent and access change" do
    visit
    assert_equal %w[#email-opt-out #record-consent], css_select("#permission-links a").pluck("href")
    record
    assert_no_difference %w[MarketingPermission.count BroadcastRecipient.count Suppression.count] do
      { "editor" => "en", "admin" => "zh-CN" }.each do |role, locale|
        @membership.update!(role:)
        @user.update!(locale:)
        visit
        links = css_select("#permission-links a").pluck("href")
        assert_equal %w[#email-opt-out #permission-drafts #record-consent], links
        links.each { |id| assert_select "#{id}[tabindex='-1']", count: 1 }
      end
      @membership.update!(role: "viewer")
      visit
      assert_select "#permission-links, #record-consent, #permission-drafts, #email-opt-out", count: 0
    end
    @membership.update!(role: "editor")
    slack = @contact.build_identity(channel_type: "slack", address: "sample-reader")
    slack.save!
    get workspace_contact_identity_permission_path(@workspace, @contact, slack)
    assert_response :success
    assert_select "#permission-links, #email-opt-out", count: 0
    assert_select "#record-consent form"
  end

  test "choosing a broadcast explains exact topics without suggesting a new grant" do
    visit
    assert_select "#permission-drafts", count: 0
    record(topic: "studio-notes")
    @workspace.broadcasts.create!(name: "Different key", topic: "studio_notes", channel_type: "email")
    Workspace.create!(name: "Other").broadcasts.create!(name: "Private issue", topic: "studio-notes", channel_type: "email")
    assert_no_difference %w[MarketingPermission.count BroadcastRecipient.count BroadcastApproval.count] do
      { "en" => /cannot be changed/, "zh-CN" => /创建后不能修改/ }.each do |locale, hint|
        @user.update!(locale:)
        visit
        assert_select "#permission-drafts a[href=?]", workspace_broadcasts_path(@workspace)
        assert_select "#permission-drafts form", count: 0
        refute_match(/Different key|Private issue/, response.body)
        get workspace_broadcasts_path(@workspace)
        assert_select "input#broadcast_topic[aria-describedby=broadcast-topic-help]"
        assert_select "#broadcast-topic-help", text: hint
      end
    end
    @membership.update!(role: "viewer")
    visit
    assert_select "#permission-drafts", count: 0
    get workspace_broadcasts_path(@workspace)
    assert_select "#broadcast-topic-help", count: 0
  end

  test "choosing a broadcast distinguishes identical names and preserves segment membership" do
    record
    @contact.update!(locale: "en")
    segment = @workspace.segments.create!(name: "Chinese readers",
      predicate: { op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "zh-CN" } ] })
    attrs = { name: "Weekly", topic: "updates", channel_type: "email" }
    manual = @workspace.broadcasts.create!(attrs)
    grouped = @workspace.broadcasts.create!(attrs.merge(segment: segment))
    { "en" => /does not add/, "zh-CN" => /不会.*加入分群/ }.each do |locale, warning|
      @user.update!(locale:)
      visit
      assert_select "#permission-drafts form", count: 2
      [ manual, grouped ].each do |draft|
        context = "draft-context-#{draft.id}"
        assert_select "##{context} a[href=?]", workspace_broadcast_path(@workspace, draft), text: /##{draft.id}\z/
        assert_select "##{context} code", text: draft.topic
        assert_select "##{context}", text: warning, count: draft == grouped ? 1 : 0
        assert_select "form[action=?] button[aria-describedby=?]", add_recipient_workspace_broadcast_path(@workspace, draft),
          "#{context} audience-change"
      end
    end
    assert_difference("BroadcastRecipient.count", 1) do
      post add_recipient_workspace_broadcast_path(@workspace, grouped), params: { authenticity_token: @token,
        contact_id: @contact.id, identity_id: @identity.id, address_version: @identity.address_version }
      assert_redirected_to workspace_broadcast_path(@workspace, grouped)
    end
    assert_equal @identity.id, grouped.broadcast_recipients.sole.channel_identity_id
    assert_empty manual.broadcast_recipients
    assert_equal 0, Broadcasts::Audience.new(grouped).segment_review.count
    visit
    assert_select "#draft-context-#{grouped.id}", count: 0
    assert_select "#draft-context-#{manual.id}", count: 1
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
    assert_select "input[name='permission[topic]']"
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

  test "a legacy all-email withdrawal hides permission entry for that address and preserves tracking revocation" do
    record
    TrackingConsent.create!(marketing_permission: MarketingPermission.sole, recorded_by: @user, source: "Separate form",
      granted_at: 1.hour.ago, retain_until: 1.day.from_now)
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "updates"))
    TopicUnsubscribe.record!(target.except("contact_id").merge("topic" => TopicUnsubscribe::ALL_TOPICS))
    visit
    assert_select "#permission-links, #record-consent", count: 0
    assert_select "#email-opt-out .profile-impact", text: /This address has opted out/
    assert_select "#email-opt-out form"
    assert_select "input[name='permission[topic]']", count: 0
    assert_select "dd", text: "Signup form v2"
    assert_select "button", text: "Revoke tracking consent"
    assert_no_difference("MarketingPermission.count") { record(topic: "future") }
    assert_response :conflict
    assert_select "input[name='permission[topic]']", count: 0

    @identity.reload.update!(address: "replacement@example.test")
    visit
    assert_select "input[name='permission[topic]']"
    assert_select "#email-opt-out .profile-impact", count: 0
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

  test "an editor reviews every email and records a topic once without replacing prior permission" do
    record
    grant = MarketingPermission.sole
    another = @contact.build_identity(channel_type: "email", address: "second@example.test")
    phone = @contact.build_identity(channel_type: "phone", address: "+12025550123")
    @contact.save!
    visit
    assert_select "#email-opt-out select[name='email_opt_out[source]']"
    assert_no_difference([ "Suppression.count", "ContactTopicOptOut.count", "ManualEmailOptOut.count" ]) { opt_out }
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
    assert_select "bdi", text: @identity.address
    assert_select "bdi", text: another.address
    refute_includes response.body, phone.address
    assert_select "strong", text: "Only the topic updates"
    assert_select "input[type=checkbox][required]"
    assert_select "input[type=submit][value='Stop this topic']"
    evidence = confirmation
    assert_difference("ManualEmailOptOut.count", 1) { opt_out(**evidence) }
    assert_response :see_other
    follow_redirect!
    assert_select "#email-opt-out li", text: /Phone.*Staff account ##{@user.id}/m
    row = ManualEmailOptOut.sole
    assert_equal [ @user, "phone", "updates" ], [ row.recorded_by, row.source, row.contact_topic_opt_out.topic ]
    refute_includes row.attributes.to_json, "example.test"
    assert_equal [ @identity.address_digest, another.address_digest ].sort, Suppression.order(:address_digest).pluck(:address_digest)
    assert_equal :unsubscribed, status
    assert another.topic_opted_out?("updates")
    refute another.topic_opted_out?("events")
    refute phone.topic_opted_out?("updates")
    assert_equal grant.attributes, MarketingPermission.sole.attributes
    assert_no_difference([ "ManualEmailOptOut.count", "Suppression.count" ]) { opt_out(**evidence, source: "email") }
    assert_equal "phone", row.reload.source
    record
    assert_response :conflict
  end

  test "an admin confirms all marketing emails in Chinese including future addresses, preserving prior scopes" do
    @user.update!(locale: "zh-CN")
    @membership.update!(role: "admin")
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "updates")))
    assert_no_difference("ManualEmailOptOut.count") { opt_out }
    fields = { scope: "all", topic: "", source: "in_person" }
    opt_out(**fields)
    assert_select "html[lang=zh-CN] h1", text: "核对邮件退订"
    assert_select "strong", text: "全部营销邮件"
    assert_select "input[type=submit][value='确认退订全部营销邮件']"
    opt_out(**fields, **confirmation)
    assert_response :see_other
    follow_redirect!
    assert_select "#email-opt-out li", text: /当面提出/
    assert_select "#email-opt-out form", count: 0
    assert_select "input[name='permission[topic]']", count: 0
    assert_select "#email-opt-out .profile-impact", text: "此联系人已退订全部营销邮件。"
    assert_equal [ "*", "updates" ], ContactTopicOptOut.for_identity(@identity).order(:topic).pluck(:topic)
    later = @contact.build_identity(channel_type: "email", address: "later@example.test")
    @contact.save!
    assert later.topic_opted_out?("future")
    get workspace_contact_identity_permission_path(@workspace, @contact, later)
    assert_response :success
    assert_select "input[name='permission[topic]']", count: 0
    phone = @contact.build_identity(channel_type: "phone", address: "+12025550125")
    @contact.save!
    get workspace_contact_identity_permission_path(@workspace, @contact, phone)
    assert_response :success
    assert_select "input[name='permission[topic]']"
    other = Workspace.create!(name: "Other").contacts.create!(email: @identity.address)
    refute other.channel_identities.sole.topic_opted_out?("future")
    record(topic: "future")
    assert_response :conflict
  end

  test "review cannot expand to all email, change source, skip confirmation or follow a changed address set" do
    assert_no_difference([ "ManualEmailOptOut.count", "Suppression.count", "ContactTopicOptOut.count" ]) do
      [ { scope: "" }, { topic: "*" }, { scope: "all" }, { source: "other" }, { topic: "bad key" } ].each do |change|
        opt_out(**change)
        assert_response :unprocessable_content
      end
      [ { scope: "all", topic: "" }, { source: "support" }, { confirmed: "0" }, { review_digest: "stale" } ].each do |change|
        opt_out
        opt_out(**confirmation.merge(change))
        assert_response :conflict
      end
      opt_out
      original = confirmation
      @contact.build_identity(channel_type: "email", address: "later@example.test")
      @contact.save!
      opt_out(**original)
      assert_response :conflict
      @identity.update!(address: "replaced@example.test")
      opt_out(address_version: "1")
      assert_response :conflict
    end
  end

  test "a cancelled or switched review cannot be confirmed from the prior page" do
    assert_no_difference([ "ManualEmailOptOut.count", "Suppression.count", "ContactTopicOptOut.count" ]) do
      opt_out
      cancelled = confirmation
      visit
      opt_out(**cancelled)
      assert_response :conflict

      other = Workspace.create!(name: "Second")
      other.memberships.create!(user: @user, role: "admin")
      opt_out
      prior = confirmation
      [ other, @workspace ].each do |workspace|
        post select_workspace_path(workspace), params: { authenticity_token: @token }
        assert_response :see_other
      end
      opt_out(**prior)
      assert_response :conflict
    end
  end

  test "a failed staff record rolls back every address and the contact withdrawal" do
    @contact.build_identity(channel_type: "email", address: "second@example.test")
    @contact.save!
    ApplicationRecord.with_connection do |db|
      db.execute(<<~SQL)
        CREATE TEMP TRIGGER refuse_staff_entry BEFORE INSERT ON manual_email_opt_outs
        BEGIN SELECT RAISE(ABORT, 'staff record failed'); END
      SQL
      begin
        assert_no_difference([ "ManualEmailOptOut.count", "Suppression.count", "ContactTopicOptOut.count" ]) do
          assert_raises(ActiveRecord::StatementInvalid) do
            ManualEmailOptOut.record!(contact: @contact, identity: @identity, member: @membership,
              address_version: @identity.address_version.to_s, scope: "topic", topic: "updates", source: "phone") do
              true
            end
          end
        end
      ensure
        db.execute("DROP TRIGGER refuse_staff_entry")
      end
    end
  end

  test "other channels, other workspaces and a former editor cannot register a withdrawal" do
    other = Workspace.create!(name: "Other")
    phone = @contact.build_identity(channel_type: "phone", address: "+12025550123")
    @contact.save!
    assert_no_difference([ "ManualEmailOptOut.count", "Suppression.count", "ContactTopicOptOut.count" ]) do
      get workspace_contact_identity_permission_path(@workspace, @contact, phone)
      assert_select "#email-opt-out", count: 0
      opt_out(identity: phone)
      assert_response :not_found
      opt_out(workspace: other)
      assert_response :not_found
      opt_out
      original = confirmation
      @membership.update!(role: "viewer")
      opt_out(**original)
      assert_response :forbidden
      visit
      assert_select "#email-opt-out", count: 0
    end
  end

  private

  def opt_out(workspace: @workspace, identity: @identity, **changes)
    input = { address_version: identity.address_version.to_s, scope: "topic", topic: "updates", source: "phone" }
    post opt_out_workspace_contact_identity_permission_path(workspace, @contact, identity),
      params: { authenticity_token: @token, email_opt_out: input.merge(changes) }
  end

  def confirmation
    { confirmed: "1", review_digest: css_select("input[name='email_opt_out[review_digest]']").sole["value"] }
  end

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
