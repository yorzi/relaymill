require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "../db/migrate/20261214000500_add_consent_bound_email_engagement"

class EngagementTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Studio")
    @password = SecureRandom.hex(18)
    @user = User.create!(email_address: "owner@example.test", password: @password)
    @workspace.memberships.create!(user: @user, role: "admin", approver: true)
    @account = @workspace.configure_ses!(region: "eu-west-1", from_address: "notes@example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    @config = { enabled: true, workspace_id: @workspace.id, from_address: @account.from_address, region: @account.region,
      postal_address: "45 River Lane, Bay City", public_origin: "https://studio.example.test", tracking_enabled: true,
      channel_revision: @account.updated_at.utc.iso8601(6), dkim_headers_verified: true, postal_address_verified: true,
      topic_arn: "arn:aws:sns:eu-west-1:123456789012:studio", configuration_set: "studio" }
    Rails.application.config.x.ses_marketing = { "channel_#{@account.id}".to_sym => @config }
    @url = "https://reader.example.test/notes?edition=7&view=all#start"
    @broadcast = @workspace.broadcasts.create!(name: "Notes", topic: "letters", channel_type: "email", channel_account: @account,
      subject: "Next issue", body_markdown: "[Read](#{@url}) and [another](https://reader.example.test/next)",
      email_format: "studio_letter", scheduled_at: 1.minute.ago)
    @identity = add_recipient("reader")
  end

  teardown do
    Rails.application.config.x.ses_marketing = {}
  end

  test "only authorized HTML is instrumented and registered destinations cannot be substituted" do
    other = add_recipient("second")
    grant
    schedule
    assert_empty EngagementEvent.all
    preview = Broadcasts::EmailMessage.render(@broadcast, @identity)
    refute_includes preview.html, "/mail/"
    assert_empty BroadcastLink.all
    plain = claim(other)
    assert_off(plain)
    data = claim(@identity)
    assert_includes data.dig(:body, :text, :data), @url
    refute_includes data.dig(:body, :text, :data), "/mail/"
    assert_equal 1, @html.css("img[src*='/mail/open']").size
    assert_equal 1, @html.css("a[aria-hidden=true][hidden][tabindex='-1'][href*='/mail/probe']").size
    assert_equal 2, @html.css("a[href*='/mail/click']").size
    assert_equal 2, BroadcastLink.count
    assert_equal data[:headers].first[:value], "<#{@html.at_css("a[href*='/unsubscribe']")["href"]}>"
    assert_empty EngagementEvent.all
    assert_no_difference "EngagementEvent.count" do
      head @click
      assert_response :found
      assert_equal @url, response.headers["Location"]
      get @click + "&url=https://other.example.test"
      assert_response :bad_request
      get @click.sub(/url_id=\d+/, "url_id=#{BroadcastLink.last.id}")
      assert_response :not_found
      get @click.sub("token=", "token=bad")
      assert_response :not_found
      get @pixel.sub("/open", "/probe")
      assert_response :not_found
    end
    travel 3.seconds do
      get @click
      assert_response :found
      assert_equal @url, response.headers["Location"]
      assert_equal "no-referrer", response.headers["Referrer-Policy"]
      assert_nil response.headers["Set-Cookie"]
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_equal [ 1, 1, 0, 0, 1, 0 ], metrics
      assert_equal 0, report.accepted
      assert_equal 2, report.current["unknown"]
      assert_equal "reader.example.test/notes", report.engagement.top_links.sole.second
      assert_equal 1, report.engagement.top_links.sole.last
      get @pixel
      assert_response :success
      assert_equal "image/gif", response.media_type
      assert_equal [ 1, 1, 1, 0, 1, 0 ], metrics
    end
  end

  test "measurement insert failure keeps a verified redirect and pixel available" do
    grant
    schedule
    claim(@identity)
    refuse_measurement("INSERT") do
      assert_no_difference "EngagementEvent.count" do
        get @click
        assert_response :found
        assert_equal @url, response.headers["Location"]
        assert_equal "no-referrer", response.headers["Referrer-Policy"]
        assert_includes response.headers["Cache-Control"], "no-store"
        assert_nil response.headers["Set-Cookie"]
        get @pixel
        assert_response :success
        assert_equal "image/gif", response.media_type
        assert_equal EngagementsController::PIXEL, response.body
        get @click + "&url=https://other.example.test"
        assert_response :bad_request
        assert_nil response.headers["Location"]
        get @click.sub("token=", "token=bad")
        assert_response :not_found
        assert_nil response.headers["Location"]
      end
    end
    assert_difference "EngagementEvent.count", 2 do
      get @click
      get @pixel
    end
  end

  test "measurement update failure rolls back the probe and preserves earlier clicks" do
    grant
    schedule
    claim(@identity)
    travel 10.seconds do
      get @click
      refute ClickEvent.links.sole.automated?
      refuse_measurement("UPDATE") do
        assert_no_difference "ClickEvent.count" do
          get @probe
          assert_response :no_content
        end
      end
      refute ClickEvent.links.sole.automated?
      assert_empty ClickEvent.probes
      get @probe
      assert_response :no_content
      assert_equal 1, ClickEvent.probes.count
      assert ClickEvent.links.sole.automated?
    end
  end

  test "a probe reclassifies clicks within five seconds in both directions only for that delivery" do
    other = add_recipient("second")
    grant(other)
    grant
    schedule
    claim(other)
    other_click = @click
    claim(@identity)
    start = Time.current.change(usec: 0) + 15.seconds
    travel_to(start - 6.seconds) { get @click }
    travel_to(start - 5.seconds) do
      get @click
      get other_click
      assert_equal [ 2, 2, 0, 0, 3, 0 ], metrics
    end
    travel_to(start) do
      get @probe
      assert_response :no_content
      assert_equal [ 2, 2, 0, 0, 3, 1 ], metrics
    end
    travel_to(start + 5.seconds) { get @click }
    travel_to(start + 6.seconds) { get @click }
    assert_equal [ false, true, false, true, false ], ClickEvent.links.order(:id).pluck(:automated)
    assert_equal [ 2, 2, 0, 0, 5, 2 ], metrics
    assert_equal 2, report.engagement.top_links.sole.last
    assert_equal 1, ClickEvent.probes.count
  end

  test "a scanner probe covers authorized retries and totals count one delivery" do
    grant
    schedule
    claim(@identity)
    former_click = @click
    former_probe = @probe
    @attempt.record_response!("failed", nil, rejection_code: "MessageRejected")
    claim(@identity, request: Struct.new(:attempt_id, :user).new(@attempt.id, @user))
    refute_equal former_click, @click
    assert_equal 2, BroadcastLink.count
    travel 3.seconds do
      get @click
      get former_click
      assert_equal [ 1, 1, 0, 0, 2, 0 ], metrics
      get former_probe
      assert_response :no_content
      assert_equal [ 0, 0, 0, 0, 2, 2 ], metrics
    end
  end

  test "rollback refuses to discard even an unused consent" do
    consent = grant
    migration = AddConsentBoundEmailEngagement.new
    ApplicationRecord.connection_pool.with_connection do |connection|
      migration.suppress_messages do
        assert_raises(ActiveRecord::IrreversibleMigration) { migration.exec_migration(connection, :down) }
      end
    end
    assert_equal consent, TrackingConsent.sole
  end

  test "fast requests without interaction, proxies and scanner clicks are separate from estimates" do
    grant
    schedule
    claim(@identity)
    travel_to(@attempt.started_at + 1.second, with_usec: true) do
      get @pixel
      get @click
      assert_equal [ 0, 0, 1, 1, 1, 1 ], metrics
      get @click, headers: { "Sec-Fetch-User" => "?1", "Sec-Fetch-Mode" => "navigate" }
      assert_equal [ 1, 1, 1, 1, 2, 1 ], metrics
    end
    travel_to(@attempt.started_at + 2.seconds, with_usec: true) do
      get @pixel, headers: { "User-Agent" => "AppleMailPrivacyProtection" }
      get @click
      assert_equal [ 1, 1, 2, 2, 3, 1 ], metrics
    end
    travel_to(@attempt.started_at + 3.seconds, with_usec: true) do
      get @probe
      assert_equal [ 0, 0, 2, 2, 3, 3 ], metrics
      assert_empty report.engagement.top_links
    end
  end

  test "explicit prefetches stay out of estimates even after the fast request window" do
    grant
    schedule
    claim(@identity)
    travel_to(@attempt.started_at + 4.seconds, with_usec: true) do
      [ { "Sec-Purpose" => "prefetch;prerender" }, { "Purpose" => "Prefetch" },
        { "X-Sec-Purpose" => "other, prefetch" } ].each do |headers|
        get @pixel, headers: headers
        assert_response :success
        get @click, headers: headers
        assert_response :found
        assert_equal @url, response.headers["Location"]
      end
      assert_equal [ 0, 0, 3, 3, 3, 3 ], metrics
      assert_empty report.engagement.top_links

      get @click, headers: { "Purpose" => "not-prefetch" }
      assert_equal [ 1, 1, 3, 3, 4, 3 ], metrics
      assert_equal 1, report.engagement.top_links.size
    end
  end

  test "revocation removes retained events and does not break the approved destination" do
    consent = grant
    schedule
    claim(@identity)
    get @click
    assert_equal 1, ClickEvent.count
    consent.revoke!(@user)
    assert_empty EngagementEvent.all
    grant
    get @click
    assert_response :found
    assert_equal @url, response.headers["Location"]
    get @pixel
    assert_empty EngagementEvent.all
    assert_equal :permission_recorded, @identity.recipient_status(topic: "letters", version: 1)
  end

  test "expiry excludes events immediately and the scheduled job erases them" do
    consent = grant
    schedule
    claim(@identity)
    get @pixel
    assert_equal 1, OpenEvent.count
    travel_to(consent.retain_until + 1.second) do
      get @click
      assert_response :found
      assert_equal [ 0, 0, 0, 0, 0, 0 ], metrics
      assert_equal 1, EngagementEvent.count
      2.times { ExpireEngagementEventsJob.perform_now }
      assert_empty EngagementEvent.all
    end
  end

  test "turning the channel off or unsubscribing stops further measurement" do
    grant
    schedule
    data = claim(@identity)
    @config.delete(:tracking_enabled)
    get @click
    assert_response :found
    assert_empty EngagementEvent.all
    @config[:tracking_enabled] = true
    post URI(data[:headers].first[:value][1...-1]).request_uri, params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    get @click
    assert_response :found
    assert_empty EngagementEvent.all
    assert_equal 1, report.unsubscribed
  end

  test "no permission at submission cannot be enlarged by later grant" do
    schedule
    travel 1.minute do
      grant
      assert_off(claim(@identity))
    end
  end

  test "plain text stays untracked and the normal withdrawal header works" do
    @broadcast.update!(email_format: "plain_text")
    grant
    schedule
    data = claim(@identity)
    assert_nil data.dig(:body, :html)
    refute_includes data.dig(:body, :text, :data), "/mail/"
    assert_nil report.engagement
    assert_empty BroadcastLink.all
    post URI(data[:headers].first[:value][1...-1]).request_uri, params: { "List-Unsubscribe" => "One-Click" }
    assert_equal 1, report.unsubscribed
  end

  test "operator must explicitly enable measurement before approval" do
    @config.delete(:tracking_enabled)
    grant
    schedule
    data = claim(@identity)
    assert_off(data)
    assert_nil report.engagement
    assert_empty BroadcastLink.all
    post URI(data[:headers].first[:value][1...-1]).request_uri, params: { "List-Unsubscribe" => "One-Click" }
    assert_equal 1, report.unsubscribed
  end

  test "a withdrawn grant and a changed identity stop requests on earlier attempts" do
    grant
    schedule
    claim(@identity)
    @identity.update!(address: "other@example.test")
    get @click
    assert_response :found
    assert_empty EngagementEvent.all
  end

  test "reports expose estimated totals and link labels without URL parameters or tokens" do
    grant
    schedule
    claim(@identity)
    travel 4.seconds do
      get @click
      get @pixel, headers: { "User-Agent" => "GoogleImageProxy" }
    end
    get new_session_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
    assert_response :redirect
    [ workspace_broadcast_path(@workspace, @broadcast),
      workspace_broadcast_approval_path(@workspace, @broadcast, @approval) ].each do |path|
      get path
      assert_response :success
      assert_select ".engagement strong", text: "1 opened · 1 clicked"
      assert_select ".engagement p", text: /Image requests · 1 total · 1 automated/
      assert_select ".engagement li", text: /reader.example.test\/notes · 1/
      refute_includes css_select(".engagement").text, "edition="
      refute_includes response.body, @attempt.reference
      refute_includes response.body, "/mail/click"
    end
  end

  test "untracked clicks stay resolvable after recipient deletion without retaining event rows" do
    grant
    schedule
    claim(@identity)
    get @click
    assert_equal 1, ClickEvent.count
    @identity.contact.destroy!
    assert_empty EngagementEvent.all
    assert_empty TrackingConsent.all
    get @click
    assert_response :found
    assert_empty EngagementEvent.all
  end

  private

  def refuse_measurement(operation)
    raise unless %w[INSERT UPDATE].include?(operation)

    ApplicationRecord.with_connection do |db|
      db.execute(<<~SQL)
        CREATE TEMP TRIGGER refuse_measurement BEFORE #{operation} ON engagement_events
        BEGIN SELECT RAISE(ABORT, 'measurement unavailable'); END
      SQL
      begin
        yield
      ensure
        db.execute("DROP TRIGGER refuse_measurement")
      end
    end
  end

  def add_recipient(name)
    contact = @workspace.contacts.create!(email: "#{name}@example.test")
    identity = contact.channel_identities.sole
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(address_version: 1, topic: "letters", granted_at: 1.day.ago, recorded_by: @user, source: "Fixture")
    @broadcast.add_recipient!(contact_id: contact.id, identity_id: identity.id)
    identity
  end

  def grant(identity = @identity)
    TrackingConsent.create!(marketing_permission: identity.marketing_permissions.sole, recorded_by: @user,
      granted_at: 1.minute.ago, retain_until: 1.day.from_now, source: "Separate preference")
  end

  def schedule
    @approval = BroadcastApproval.submit!(@broadcast, @user)
    assert_equal :ok, @approval.decide!(@user, "approved")
    schedule = Broadcasts::Schedule.new(@approval)
    assert_equal :ok, schedule.register!(@user)
    schedule.start_if_due!(Time.current)
  end

  def claim(identity, request: nil)
    target = @broadcast.deliveries.find_by!(channel_identity_id: identity.id)
    @attempt, _, payload = Broadcasts::SubmitDelivery.new(target, request: request).claim
    data = payload.dig(:content, :simple)
    if (html = data.dig(:body, :html, :data))
      @html = Nokogiri::HTML5.parse(html)
      @pixel = path_for("img", "src", "open")
      @probe = path_for("a", "href", "probe")
      @click = path_for("a", "href", "click")
    end
    data
  end

  def path_for(element, attr, signal)
    node = @html.at_css("#{element}[#{attr}*='/mail/#{signal}']")
    URI(node[attr]).request_uri if node
  end

  def assert_off(data)
    refute_includes data.dig(:body, :html, :data), "/mail/"
    assert_includes data.dig(:body, :html, :data), "/unsubscribe?"
    assert_includes data.dig(:body, :text, :data), @url
  end

  def report
    Broadcasts::DeliveryReport.new(@approval)
  end

  def metrics
    current = report.engagement
    [ current.opened_human, current.clicked_human, current.opened_raw, current.opened_automated, current.clicked_raw, current.clicked_automated ]
  end
end
