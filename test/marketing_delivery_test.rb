require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"
require_relative "support/test_log_audit"
require "webmock/minitest"
require "open3"
require_relative "support/local_smtp"
require_relative "support/synthetic_mailbox"
require_relative "support/signed_notification"
require_relative "support/submission_worker"
require_relative "support/after_marketing_attempt"

class MarketingDeliveryTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false
  include ActiveSupport::Testing::ConstantStubbing
  include WebMock::API
  include SignedNotification
  include AfterMarketingAttempt
  ENDPOINT = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"
  TEST_COPY_COUNTS = %w[Contact ChannelIdentity MarketingPermission BroadcastRecipient BroadcastApproval
    Delivery DeliveryAttempt DeliveryReceipt BroadcastLink ClickEvent OpenEvent SolidQueue::Job].map { |name| "#{name}.count" }.freeze

  setup do
    # This class commits its cache writes. Keep unrelated sign-ins out of
    # the same rate-limit bucket, while retaining the limit within a test.
    @cache_prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "marketing-check-#{SecureRandom.hex(6)}"
    @workspace = Workspace.create!(name: "Studio")
    @password = SecureRandom.hex(16)
    @user = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: @password)
    @workspace.memberships.create!(user: @user, role: "admin", approver: true)
    @account = @workspace.configure_ses!(region: "eu-west-1", from_address: "studio@example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    @settings = { enabled: true, workspace_id: @workspace.id, from_address: @account.from_address, region: @account.region,
      postal_address: "45 River Lane, Bay City", public_origin: "https://studio.example.test",
      channel_revision: @account.updated_at.utc.iso8601(6), dkim_headers_verified: true, postal_address_verified: true,
      topic_arn: "arn:aws:sns:eu-west-1:123456789012:studio", configuration_set: "studio" }
    Rails.application.config.x.ses_marketing = { "channel_#{@account.id}".to_sym => @settings }
    @broadcast = @workspace.broadcasts.create!(name: "Issue", topic: "notes", channel_type: "email", channel_account: @account,
      subject: "Hi {{ contact.name }}", body_markdown: "## For {{ contact.email }}", email_format: "studio_letter",
      scheduled_at: 1.minute.ago)
    contact = @workspace.contacts.build(name: "Alder")
    contact.build_identity(channel_type: "email", address: "primary@example.test")
    @identity = contact.build_identity(channel_type: "email", address: "secondary@example.test")
    @identity.subscribed = true
    contact.save!
    @identity.marketing_permissions.create!(address_version: 1, topic: "notes", granted_at: 1.day.ago, recorded_by: @user, source: "Fixture")
    @broadcast.add_recipient!(contact_id: contact.id, identity_id: @identity.id)
  end

  teardown do
    Rack::Attack.cache.prefix = @cache_prefix
    Rails.application.config.x.smtp_channels = {}
    Rails.application.config.x.ses_marketing = {}
    # These checks need real transaction boundaries, so clean up only their own workspace.
    @workspace.sequences.destroy_all
    ids = Delivery.where(workspace_id: @workspace.id).select(:id)
    attempts = DeliveryAttempt.where(delivery_id: ids)
    DeliveryReceipt.where(delivery_attempt_id: attempts.select(:id)).delete_all
    attempts.delete_all
    [ Delivery, BroadcastRecipient, Suppression, AddressSuppression, ContactTopicOptOut ].each { |model| model.where(workspace_id: @workspace.id).delete_all }
    BroadcastApproval.where(broadcast_id: @workspace.broadcasts.select(:id)).delete_all
    MarketingPermission.where(channel_identity_id: ChannelIdentity.where(workspace_id: @workspace.id).select(:id)).delete_all
    @broadcast.destroy! if @broadcast.segment_id # The workspace destroys its segments before its broadcasts.
    @workspace.destroy!
    @user.destroy!
  end

  test "one scan decodes the two stored audience columns just for first claim and first handoff" do
    prepare_segment_claims
    @approval.reload
    columns = { @approval.snapshot_before_type_cast => :rows, @approval.recipient_input_digests_before_type_cast => :inputs }
    counts = Hash.new(0)
    trace = TracePoint.new(:call) do |frame|
      next unless frame.method_id == :deserialize && frame.self.is_a?(ActiveRecord::Type::Json)

      name = columns[frame.binding.local_variable_get(:value)]
      counts[name] += 1 if name
    end
    trace.enable(target_thread: Thread.current) { submit }

    assert_equal @readers.map(&:address), @submitted
    assert_equal({ rows: 2, inputs: 2 }, counts)
  end

  test "a loaded audience edited in memory cannot populate or reuse a scan entry" do
    prepare_segment_claims
    cache = Broadcasts::Intent::AudienceDigests.new
    Broadcasts::SubmitDelivery.call(@claims.first, audience_cache: cache)
    assert_equal [ @readers.first.address ], @submitted

    %i[snapshot recipient_input_digests].each do |column|
      copy = BroadcastApproval.find(@approval.id)
      values = copy.public_send(column)
      if column == :snapshot
        values.last[2] = "2"
      else
        values[values.keys.last] = "f" * 64
      end
      refute copy.matches_draft?(audience_cache: cache)
      assert BroadcastApproval.find(@approval.id).matches_draft?(audience_cache: cache)
    end
  end

  test "a different stored audience after commit blocks the second handoff and all later claims" do
    prepare_segment_claims
    cache = Broadcasts::Intent::AudienceDigests.new
    Broadcasts::SubmitDelivery.call(@claims.first, audience_cache: cache)
    changed = @approval.snapshot.deep_dup
    changed.last[2] = "2"
    replace = -> { BroadcastApproval.where(id: @approval.id).update_all(snapshot: changed) }
    after_marketing_attempt(replace) { Broadcasts::SubmitDelivery.call(@claims.second, audience_cache: cache) }
    Broadcasts::SubmitDelivery.call(@claims.last, audience_cache: cache)
    submit

    assert_equal [ @readers.first.address ], @submitted
    assert_equal "superseded", @approval.reload.status
    assert_equal %w[provider_accepted unknown suppressed], @claims.map { |row| row.reload.status }
    assert_equal "unknown", @claims.second.delivery_attempts.sole.outcome
    assert_empty @claims.last.delivery_attempts
  end

  test "one scan recomputes each audience digest only for the first claim and first handoff" do
    prepare_segment_claims
    snapshot = @approval.snapshot
    inputs = @approval.recipient_input_digests
    counts = Hash.new(0)
    trace = TracePoint.new(:call) do |frame|
      next unless frame.method_id == :digest && frame.self == Broadcasts::Intent

      value = frame.binding.local_variable_get(:value)
      counts[:snapshot] += 1 if snapshot.eql?(value)
      counts[:inputs] += 1 if inputs.eql?(value)
    end
    trace.enable(target_thread: Thread.current) { submit }

    assert_equal @readers.map(&:address), @submitted
    assert_equal({ snapshot: 2, inputs: 2 }, counts)
  end

  %i[snapshot recipient_input_digests].each do |column|
    test "a change in the stored #{column} after the first handoff stops the remaining claims" do
      prepare_segment_claims
      replacement = @approval.public_send(column).deep_dup
      if column == :snapshot
        replacement.last[2] = "2"
      else
        replacement[@readers.last.contact_id.to_s] = "f" * 64
      end
      refute_equal @approval.public_send(column), replacement
      assert_equal @approval.public_send(column).size, replacement.size
      stub_request(:post, ENDPOINT).to_return do
        # Simulate a different stored copy without changing the approval ID,
        # its recorded intent or the next reader's own approved fields.
        BroadcastApproval.where(id: @approval.id).update_all(column => replacement)
        { body: { MessageId: "first" }.to_json }
      end
      submit
      assert_requested :post, ENDPOINT, times: 1
      assert_equal "superseded", @approval.reload.status
      assert_equal %w[provider_accepted suppressed suppressed], @claims.map { |delivery| delivery.reload.status }
      assert_empty DeliveryAttempt.where(delivery: @claims.drop(1))
    end
  end

  test "an unchanged stored audience still checks the next reader after the attempt commits" do
    prepare_segment_claims
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@readers.second, topic: "notes"))
    second = @claims.second.id
    withdraw = lambda do |attempt|
      next unless attempt.delivery_id == second

      OutboundCalls.check_transactions!
      TopicUnsubscribe.record!(target)
    end
    DeliveryAttempt.after_create_commit(withdraw)
    begin
      submit
    ensure
      DeliveryAttempt.skip_callback(:commit, :after, withdraw)
    end
    submit

    assert_equal [ @readers.first.address, @readers.third.address ], @submitted
    assert_equal "unknown", @claims.second.reload.delivery_attempts.sole.outcome
    assert @readers.second.reload.topic_opted_out?("notes")
    assert_equal "approved", @approval.reload.status
  end

  test "a quiet handoff snapshot reads an eligible broadcast without reserving a writer" do
    prepare_delivery
    attempt, account, _, consent = Broadcasts::SubmitDelivery.new(@delivery).claim
    starts = []
    watch = lambda do |event|
      sql = event.payload[:sql]
      starts << sql.upcase if event.payload[:name] == "TRANSACTION" && /\ABEGIN/i.match?(sql)
    end
    allowed = ActiveSupport::Notifications.subscribed(watch, "sql.active_record") do
      Broadcasts::MarketingHandoff.allowed?(attempt, account, consent)
    end
    assert allowed
    assert_equal [ "BEGIN DEFERRED TRANSACTION" ], starts
    assert_equal "unknown", attempt.reload.outcome
    OutboundCalls.check_transactions!
  end

  test "a withdrawal committed during the handoff snapshot stops the call without replay" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    withdraw_during_handoff(@identity)
    submit
    assert_not_requested :post, ENDPOINT
    assert_equal "unknown", @delivery.reload.status
    assert_equal "unknown", @delivery.delivery_attempts.sole.outcome
    refute @delivery.retryable?
  end

  test "an unrelated commit during the handoff snapshot preserves one eligible request" do
    other = add_sample(1, select_recipient: false)
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "eligible" })
    withdraw_during_handoff(other)
    submit
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "provider_accepted", @delivery.reload.status
    assert_equal "provider_accepted", @delivery.delivery_attempts.sole.outcome
  end

  test "a new sender between commit and transport keeps the original attempt unknown" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    after_marketing_attempt(-> { @account.update!(from_address: "changed@example.test") }) { submit }
    submit
    assert_not_requested :post, ENDPOINT
    assert_equal "unknown", @delivery.reload.delivery_attempts.sole.outcome
    refute @delivery.retryable?
  end

  test "a tracking withdrawal between commit and transport holds the rendered copy" do
    @settings[:tracking_enabled] = true
    consent = TrackingConsent.create!(marketing_permission: @identity.marketing_permissions.sole, recorded_by: @user,
      granted_at: 1.hour.ago, retain_until: 1.day.from_now, source: "synthetic")
    prepare_delivery
    assert_equal consent, TrackingConsent.for_approval(@approval, @identity)
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    after_marketing_attempt(-> { consent.revoke!(@user) }) { submit }
    submit
    assert_not_requested :post, ENDPOINT
    assert_equal "unknown", @delivery.reload.delivery_attempts.sole.outcome
  end

  test "personalization drift between commit and transport holds only the changed reader" do
    other = add_sample(1)
    schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    changed = @broadcast.deliveries.find_by!(channel_identity_id: @identity.id)
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "second" })
    after_marketing_attempt(-> { @identity.contact.update!(name: "Edited") }) do
      Broadcasts::SubmitDelivery.call(changed)
    end
    2.times { submit }
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "unknown", changed.reload.delivery_attempts.sole.outcome
    assert_equal "provider_accepted", @broadcast.deliveries.find_by!(channel_identity_id: other.id).delivery_attempts.sole.outcome
  end

  test "broadcast holds a topic withdrawal between commit and transport" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes"))
    after_marketing_attempt(-> { TopicUnsubscribe.record!(target) }) { submit }
    submit
    assert_not_requested :post, ENDPOINT
    assert_equal "unknown", @delivery.reload.status
    assert_equal "unknown", @delivery.delivery_attempts.sole.outcome
    refute @delivery.retryable?
  end

  test "retry holds a revoked decision between commit and transport" do
    reject_delivery
    after_marketing_attempt(-> { assert_equal :ok, @approval.revoke!(@user) }) { retry_rejected }
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "unknown", @delivery.reload.status
    assert_equal @attempt.id, @delivery.delivery_attempt.retry_of_id
    assert_nil retry_rejected
    assert_equal 2, @delivery.delivery_attempts.count
  end

  test "SMTP uses the approved secondary address and two MIME parts with one working unsubscribe link" do
    use_smtp
    prepare_delivery
    server = LocalSmtp.new(@smtp, reply: :quit_drop).run { 2.times { submit } }
    assert_equal 1, server.connections
    assert server.authenticated
    assert server.check_one_click!("marketing") if ENV["RELAYMILL_TEST_SMTP_DKIM"] == "1"
    assert_equal "<#{@identity.address}>", server.recipient
    assert_equal "<#{@smtp[:from_address]}>", server.sender
    assert_equal "provider_accepted", @delivery.reload.status
    assert_nil @delivery.delivery_attempt.provider_message_id
    assert_empty @delivery.delivery_attempt.topic_arn
    assert_not_requested :post, ENDPOINT
    mail = Mail.read_from_string(server.message)
    assert_equal [ @identity.address ], mail.to
    assert_equal [ @smtp[:reply_to] ], mail.reply_to
    assert_equal [ @smtp[:from_address] ], mail.from
    assert_equal "Hi Alder", mail.subject
    assert_equal "List-Unsubscribe=One-Click", mail["List-Unsubscribe-Post"].value
    url = mail["List-Unsubscribe"].value[1...-1]
    assert url.start_with?("https://studio.example.test/unsubscribe?token=")
    [ mail.text_part, mail.html_part ].each do |part|
      [ @identity.address, url, @settings[:postal_address] ].each { |value| assert_includes part.decoded, value }
    end
    sign_in_for_report
    get @report_path, params: { results: "awaiting_feedback" }
    assert_response :success
    assert_includes response.body, "1 accepted by SMTP"
    assert_includes response.body, "Accepted by SMTP"
    assert_includes response.body, @smtp[:reply_to]
    refute_match(/SES|without feedback|hard bounce|complaint/i, css_select("#delivery-report").text)
    %w[delivered bounced complained].each do |filter|
      get @report_path, params: { results: filter }
      assert_select "#delivery-report article", count: 1
      assert_select "#delivery-report details[open]", count: 0
      assert_select "#delivery-report .report-refresh a[href*='results=']", count: 0
    end
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select "#delivery-summary dt", text: "Accepted by SMTP"
    assert_select "#delivery-summary dt", text: "Delivered", count: 0
    post URI(url).request_uri, params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    assert @identity.topic_opted_out?("notes")
    get @report_path, params: { results: "unsubscribed" }
    assert_select "#delivery-report article p", text: /Unsubscribed through this message ·/
    assert_select "#delivery-report article h3", text: /Accepted by SMTP/
    @user.update!(locale: "zh-CN")
    get @report_path, params: { results: "unsubscribed" }
    assert_select "#delivery-report article h3", text: /SMTP 已受理/
    assert_select "#delivery-report article p", text: /通过这封邮件退订/
    refute_match(/SES|硬退信|投诉/, css_select("#delivery-report").text)
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select "#delivery-summary dt", text: "SMTP 已受理"
    assert_select "#delivery-summary p", text: /无法确认送达或进入收件箱/
    assert_select "#delivery-summary dt", text: "已送达", count: 0
    assert_empty @delivery.delivery_attempt.delivery_receipts
    assert_equal 1, Broadcasts::DeliveryReport.new(@approval).unsubscribed
  end

  test "SMTP delivers the bilingual studio letter to an offline reader" do
    @settings[:postal_address] = "Studio " + "A" * 155
    use_smtp
    subject = "第七期 · {{ contact.name }} · " + "春夏秋冬" * 12
    @broadcast.update!(subject:, body_markdown: <<~MARKDOWN)
      ## 工作记录 · Studio notes
      {{ contact.email }}

      ~~~
      sample = "#{ "x" * 120 }"
        keep indentation
      ~~~

      [#{ "L" * 120 }](https://example.test/notes?issue=7&lang=zh)
    MARKDOWN
    prepare_delivery
    server = LocalSmtp.new(@smtp).run { submit }
    assert_equal 1, server.connections
    assert_equal "provider_accepted", @delivery.reload.status
    assert_not_requested :post, ENDPOINT
    mail = Mail.read_from_string(server.message)
    assert_equal subject.sub("{{ contact.name }}", "Alder"), mail.subject
    assert_equal %w[text/plain text/html], mail.parts.map(&:mime_type)
    mail.parts.each do |part|
      text = part.decoded.force_encoding("UTF-8")
      assert text.valid_encoding?
      assert text.include?("工作记录") && text.include?(@identity.address) && text.include?(@settings[:postal_address])
    end
    return unless ENV["RELAYMILL_TEST_SMTP_LAYOUT"] == "1"

    # Never include the MIME body or one-click link in test failures.
    reader = Rails.root.join("test/support/read_studio_letter.py")
    output, error, status = Open3.capture3("python3", "-I", "-B", reader.to_s, stdin_data: server.message, binmode: true)
    assert status.success? && error.empty? && output == "PASS received studio letter\n", "Offline letter check failed"

    missing = server.message.sub(/^List-Unsubscribe-Post:/i, "X-Removed:")
    assert missing != server.message
    output, error, status = Open3.capture3("python3", "-I", "-B", reader.to_s, stdin_data: missing, binmode: true)
    assert status.exitstatus == 1 && output.empty? && error == "Offline letter check failed\n"
  end

  test "SMTP holds an uncertain submission after the server reads DATA but disconnects" do
    use_smtp
    prepare_delivery
    server = LocalSmtp.new(@smtp, reply: :drop).run { 2.times { submit } }
    assert_equal 1, server.connections
    assert server.message.present?
    assert_equal "unknown", @delivery.reload.status
    assert_equal "unknown", @delivery.delivery_attempt.outcome
    assert_equal 0, Broadcasts::DeliveryReport.new(@approval).accepted
    assert_equal "awaiting_confirmation", @broadcast.reload.status
  end

  test "SMTP records a definitive rejection once over implicit TLS" do
    use_smtp(port: 465, reply_to: nil)
    TestLogAudit.watch(:smtp_credentials, @smtp[:username], @smtp[:password])
    TestLogAudit.watch(:operator_login, @user.email_address, @password)
    prepare_delivery
    server = LocalSmtp.new(@smtp, reply: :reject).run { 2.times { submit } }
    assert_equal 1, server.connections
    assert server.authenticated
    assert_nil Mail.read_from_string(server.message).reply_to
    assert_equal "failed", @delivery.reload.status
    assert_equal "failed", @delivery.delivery_attempt.outcome
    assert_equal 0, Broadcasts::DeliveryReport.new(@approval).accepted
  end

  test "SMTP timeout after DATA holds the claim and leaves the next job idle" do
    use_smtp
    @broadcast.update!(subject: "你好，{{ contact.name }}", email_format: "plain_text", body_markdown: "第一行\n.\n第二行")
    prepare_delivery
    server = LocalSmtp.new(@smtp, reply: :timeout).run { 2.times { submit } }
    assert_equal 1, server.connections
    mail = Mail.read_from_string(server.message)
    assert_equal "你好，Alder", mail.subject
    assert_includes mail.body.decoded.force_encoding("UTF-8").gsub("\r\n", "\n"), "第一行\n.\n第二行"
    assert_equal "unknown", @delivery.reload.status
    assert_equal "unknown", @delivery.delivery_attempt.outcome
    assert @delivery.delivery_attempt.responded_at
  end

  test "SMTP rechecks the connection binding, sender revision and compliance profile before submission" do
    use_smtp
    @smtp[:marketing][:dkim_headers_verified] = false
    assert_raises(BroadcastApproval::InvalidSubmission) { BroadcastApproval.submit!(@broadcast, @user) }
    @smtp[:marketing][:dkim_headers_verified] = true
    approval = BroadcastApproval.submit!(@broadcast, @user)
    @smtp[:reply_to] = "changed@example.test"
    new_account = RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id).activate!(@workspace)
    assert_equal "superseded", approval.reload.status
    assert_equal [ :smtp_sender ], Broadcasts::MarketingProfile.diagnostics(new_account)
    @smtp[:marketing][:channel_revision] = new_account.updated_at.utc.iso8601(6)
    @broadcast.reload
    prepare_delivery
    @smtp[:password] = SecureRandom.hex(20)
    submit
    assert_suppressed
    assert_equal "approval_invalid", @delivery.suppression_reason
  end

  %i[personalization withdrawal role].each do |change|
    test "web submission rechecks #{change} after rendering and preserves the existing review" do
      @approval = schedule_broadcast
      original = @approval.intent_digest
      @user.update!(locale: "zh-CN") if change == :personalization
      sign_in_for_report
      get workspace_broadcast_path(@workspace, @broadcast)
      token = css_select('meta[name="csrf-token"]').sole["content"]
      renders = 0
      probe = TracePoint.new(:return) do |frame|
        next unless frame.method_id == :render && frame.defined_class == Broadcasts::EmailMessage::Template

        renders += 1
        ApplicationRecord.connection_pool.with_connection { |connection| refute connection.transaction_open? }
        Thread.new do
          ApplicationRecord.connection_pool.with_connection do
            case change
            when :personalization
              Contact.find(@identity.contact_id).update!(name: "Updated name")
            when :withdrawal
              identity = ChannelIdentity.find(@identity.id)
              TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "notes")))
            when :role
              Membership.find_by!(workspace_id: @workspace.id, user_id: @user.id).update!(role: "viewer")
            end
          end
        end.value
      end

      probe.enable(target_thread: Thread.current) do
        post workspace_broadcast_approvals_path(@workspace, @broadcast), params: { authenticity_token: token }
      end
      assert_equal 1, renders
      if change == :role
        assert_response :forbidden
      else
        assert_redirected_to workspace_broadcast_path(@workspace, @broadcast)
        follow_redirect!
        assert_select "[role=alert]", text: /检查期间邮件、发件人或收件人已变化/ if change == :personalization
        assert ChannelIdentity.find(@identity.id).topic_opted_out?("notes") if change == :withdrawal
      end
      assert_equal [ [ @approval.id, "approved", "scheduled", original ] ],
        @broadcast.broadcast_approvals.pluck(:id, :status, :schedule_state, :intent_digest)
      assert_empty @broadcast.deliveries
      assert_not_requested :post, ENDPOINT
    end
  end

  test "a changed saved body cannot replace the reviewed test copy" do
    sign_in_for_report
    get workspace_broadcast_preview_path(@workspace, @broadcast, copy: "test")
    token = css_select("meta[name=csrf-token]").sole["content"]
    revision = css_select('.test-copy input[name="revision"]').first&.[]("value")
    request = stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    @broadcast.update!(body_markdown: "Updated by another editor")
    post test_email_workspace_broadcast_preview_path(@workspace, @broadcast),
      params: { authenticity_token: token, revision: revision }
    assert_not_requested request
    assert_response :see_other
    follow_redirect!
    assert_select "[role=alert]", text: /Review the updated test copy/
    assert_select ".test-copy button", count: 1
  end

  test "a tab in the subject prevents an SES test copy" do
    @broadcast.update!(email_format: "plain_text", subject: "Weekly\t{{ contact.name }}")
    assert_incomplete_test_copy(:invalid_subject)
  end

  test "the test prefix cannot replace a missing subject" do
    @broadcast.update!(subject: "")
    assert_incomplete_test_copy(:invalid_subject)
  end

  test "a studio letter with only a link definition has no text for an SMTP test copy" do
    use_smtp
    @user.update!(locale: "zh-CN")
    @broadcast.update!(body_markdown: "[draft]: https://example.test/story")
    assert_predicate Broadcasts::TestCopy.new(@broadcast, @user).message.text, :blank?
    assert_incomplete_test_copy(:missing_text)
  end

  test "SES sends the exact operator preview, independent of contact selection and marketing state" do
    @settings[:tracking_enabled] = true
    @user.update!(locale: "zh-CN")
    @broadcast.update!(subject: "你好 {{ contact.name }}", body_markdown:
      "## {{ contact.email }}\n\n**{{ contact.locale }}** [详情](https://example.test/story)")
    @approval = BroadcastApproval.submit!(@broadcast, @user)
    sign_in_for_report
    target = workspace_broadcast_preview_path(@workspace, @broadcast)
    captured = html = text = nil
    request = stub_request(:post, ENDPOINT).to_return do |call|
      captured = JSON.parse(call.body)
      { status: 200, headers: { "Content-Type" => "application/json" }, body: { MessageId: "only-test" }.to_json }
    end
    assert_no_difference TEST_COPY_COUNTS do
      get target, params: { identity_id: @identity.id }
      assert_select ".test-copy button", count: 0
      assert_select ".test-copy a", text: "核对我的测试副本"
      get css_select(".test-copy a").sole["href"]
      assert_response :success
      assert_select "main[lang='zh-CN']"
      assert_includes response.headers["Cache-Control"], "no-store"
      assert_not_includes response.body, @identity.address
      assert_select "article h2", text: "[Test] 你好 Test reader"
      html = css_select("iframe[sandbox]").sole["srcdoc"]
      assert_includes html, @user.email_address
      assert_match(/font-size:/, Nokogiri::HTML5(html).at_css("h2")["style"])
      revision = css_select(".test-copy input[name=revision]").sole["value"]
      get css_select("nav.preview-parts a").last["href"]
      text = css_select(".mail-body").sole.text
      assert_includes text, "zh-CN"
      assert_equal revision, css_select(".test-copy input[name=revision]").sole["value"]
      assert_not_requested request
      post test_email_workspace_broadcast_preview_path(@workspace, @broadcast), params: {
        authenticity_token: css_select("meta[name=csrf-token]").sole["content"],
        revision: revision, copy: "test", part: "text", identity_id: @identity.id,
        to: @identity.address, subject: "different", body_markdown: "different"
      }
      assert_response :see_other
      follow_redirect!
      assert_select "[role=status]", text: /已受理测试邮件/
      assert_equal text, css_select(".mail-body").sole.text
      assert_equal "pending", @approval.reload.status
    end
    assert_requested request, times: 1
    assert_equal %w[Content Destination FromEmailAddress], captured.keys.sort
    assert_equal({ "ToAddresses" => [ @user.email_address ] }, captured["Destination"])
    assert_equal @account.from_address, captured["FromEmailAddress"]
    simple = captured.dig("Content", "Simple")
    assert_equal %w[Body Subject], simple.keys.sort
    assert_equal "[Test] 你好 Test reader", simple.dig("Subject", "Data")
    assert_equal html, simple.dig("Body", "Html", "Data")
    assert_equal text, simple.dig("Body", "Text", "Data")
    refute_match(/secondary@|primary@|unsubscribe|\/mail\/|River Lane|Alder/, captured.to_json)
  end

  test "stale sender, locale, email address, missing revision and recovery pause never call a provider" do
    sign_in_for_report
    path = workspace_broadcast_preview_path(@workspace, @broadcast, copy: "test")
    send_path = test_email_workspace_broadcast_preview_path(@workspace, @broadcast)
    request = stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    [ -> { @account.touch }, -> { @user.update!(locale: "zh-CN") },
      -> { @user.update!(email_address: "#{SecureRandom.hex(8)}@example.test") },
      -> { @broadcast.update!(email_format: "plain_text") } ].each do |change|
      get path
      token = css_select("meta[name=csrf-token]").sole["content"]
      revision = css_select(".test-copy input[name=revision]").sole["value"]
      change.call
      post send_path, params: { authenticity_token: token, revision: revision, copy: "test" }
      assert_response :see_other
      follow_redirect!
      assert_select "[role=alert]", text: /未发信|No message was sent/
    end
    get path
    token = css_select("meta[name=csrf-token]").sole["content"]
    revision = css_select(".test-copy input[name=revision]").sole["value"]
    post send_path, params: { authenticity_token: token }
    assert_response :see_other
    with_dispatch_pause do
      post send_path, params: { authenticity_token: token, revision: revision, copy: "test" }
      assert_redirected_to path
      follow_redirect!
      assert_select ".test-copy button", count: 0
      assert_select "[role=status]", text: /已停发/
    end
    assert_not_requested request
  end

  test "a timeout on a plain test copy reports uncertainty without creating retry or approval records" do
    @broadcast.update!(email_format: "plain_text")
    sign_in_for_report
    request = stub_request(:post, ENDPOINT).with do |call|
      JSON.parse(call.body).dig("Content", "Simple", "Body").keys == [ "Text" ]
    end.to_timeout
    assert_no_difference TEST_COPY_COUNTS do
      get workspace_broadcast_preview_path(@workspace, @broadcast, copy: "test")
      post test_email_workspace_broadcast_preview_path(@workspace, @broadcast), params: {
        authenticity_token: css_select("meta[name=csrf-token]").sole["content"],
        revision: css_select(".test-copy input[name=revision]").sole["value"] }
      follow_redirect!
      assert_select "[role=status]", text: /acceptance is unknown/
    end
    assert_requested request, times: 1
  end

  test "an earlier channel page cannot test a replacement sender or inspect its account" do
    sign_in_for_report
    path = workspace_ses_channel_path(@workspace)
    get path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    test_path = test_email_workspace_ses_channel_path(@workspace)
    check_path = account_status_workspace_ses_channel_path(@workspace)
    actions = [ test_path, check_path ].to_h do |action|
      field = css_select("form[action='#{action}'] input[name=channel_revision]").first
      [ action, { authenticity_token: token, channel_revision: field&.[]("value") }.compact ]
    end
    other = open_session
    other.get new_session_path
    other.post session_path, params: { email_address: @user.email_address, password: @password,
      authenticity_token: other.css_select('meta[name="csrf-token"]').sole["content"] }
    other.get path
    other.patch path, params: { channel: { region: @account.region, from_address: "changed@example.test" },
      authenticity_token: other.css_select('meta[name="csrf-token"]').sole["content"] }
    assert_equal "changed@example.test", @account.reload.from_address
    submission = stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "synthetic-test" })
    status = stub_request(:get, "https://email.eu-west-1.amazonaws.com/v2/email/account").to_return_json(body: { SendingEnabled: true })
    actions.each do |action, fields|
      post action, params: fields
      assert_not_requested submission
      assert_not_requested status
      assert_response :conflict
      assert_select "[role=alert]", text: /sender settings have changed/
      assert_select "input[type=password][value]", count: 0
    end
    assert actions.values.all? { |fields| fields[:channel_revision].present? }
  end

  test "a completed test still reports the original outcome if settings change before the redirect" do
    sign_in_for_report
    get workspace_ses_channel_path(@workspace)
    path = test_email_workspace_ses_channel_path(@workspace)
    revision = css_select("form[action='#{path}'] input[name=channel_revision]").sole["value"]
    submission = stub_request(:post, ENDPOINT).with do |request|
      JSON.parse(request.body)["FromEmailAddress"] == "studio@example.test"
    end.to_return_json(body: { MessageId: "synthetic-original" })
    post path, params: { authenticity_token: css_select('meta[name="csrf-token"]').sole["content"], channel_revision: revision }
    assert_response :see_other
    @account.update!(from_address: "updated@example.test")
    follow_redirect!
    assert_select "[role=status]", text: /previous sender settings.*accepted the test email/
    assert_select "#saved-sender", text: /updated@example\.test/
    get workspace_ses_channel_path(@workspace)
    assert_select "[role=status]", count: 0
    assert_requested submission, times: 1
  end

  test "SMTP test copies go only to the signed-in user and pause applies before any connection" do
    use_smtp(port: 465)
    sender = RelayMill::Senders::Registry.fetch(:smtp)
    with_dispatch_pause { assert_equal :paused, sender.setup_test(account: @account, user: @user) }
    ApplicationRecord.transaction do
      assert_raises(OutboundCalls::OpenTransaction) { sender.setup_test(account: @account, user: @user) }
    end
    sign_in_for_report
    get workspace_ses_channel_path(@workspace)
    csrf = css_select('meta[name="csrf-token"]').sole["content"]
    sender_revision = css_select("#smtp input[name=channel_revision]").sole["value"]
    server = LocalSmtp.new(@smtp).run do
      post test_email_workspace_smtp_channel_path(@workspace),
        params: { authenticity_token: csrf, to: @identity.address, channel_revision: sender_revision }
    end
    follow_redirect!
    assert_includes response.body, "SMTP accepted the test email"
    assert_equal "<#{@user.email_address}>", server.recipient
    assert_equal [ @user.email_address ], Mail.read_from_string(server.message).to
    get workspace_broadcast_preview_path(@workspace, @broadcast, copy: "test")
    assert_select "dd", text: @smtp[:reply_to]
    html = css_select("iframe").sole["srcdoc"]
    revision = css_select(".test-copy input[name=revision]").sole["value"]
    get css_select("nav.preview-parts a").last["href"]
    text = css_select(".mail-body").sole.text
    preview = LocalSmtp.new(@smtp)
    assert_no_difference TEST_COPY_COUNTS do
      preview.run do
        post test_email_workspace_broadcast_preview_path(@workspace, @broadcast),
          params: { authenticity_token: csrf, revision: revision, identity_id: @identity.id, to: @identity.address }
      end
      follow_redirect!
      assert_select "[role=status]", text: /SMTP accepted the test email/
    end
    if ENV["RELAYMILL_TEST_SMTP_DKIM"] == "1"
      assert server.check_one_click!("operator")
      assert preview.check_one_click!("operator")
    end
    assert_equal "<#{@user.email_address}>", preview.recipient
    mail = Mail.read_from_string(preview.message)
    assert_equal "[Test] Hi Test reader", mail.subject
    assert_equal [ @user.email_address ], mail.to
    assert_equal [ @smtp[:reply_to] ], mail.reply_to
    assert_equal [ @account.from_address ], mail.from
    assert_nil mail["List-Unsubscribe"]
    assert_nil mail["List-Unsubscribe-Post"]
    assert_equal html.strip, mail.html_part.decoded.gsub("\r\n", "\n").strip
    assert_equal text.strip, mail.text_part.decoded.gsub("\r\n", "\n").strip
    refute_includes preview.message, @identity.address
    assert_empty @broadcast.deliveries
  end

  test "SMTP refuses plaintext and a mismatched TLS certificate before authentication" do
    use_smtp
    server = LocalSmtp.new(@smtp, reply: :no_starttls).run do
      assert_equal :smtp_rejected, RelayMill::Senders::Smtp.setup_test(account: @account, user: @user)
    end
    refute server.authenticated
    use_smtp(host: "other.example.test")
    server = LocalSmtp.new(@smtp, reply: :wrong_host).run do
      assert_equal :unknown, RelayMill::Senders::Smtp.setup_test(account: @account, user: @user)
    end
    refute server.authenticated
  end

  test "a scheduled letter submits once to the approved secondary address with a usable topic link" do
    prepare_delivery
    mail = nil
    stub_request(:post, ENDPOINT).to_return do |request|
      assert_equal 0, ApplicationRecord.connection_pool.with_connection(&:open_transactions)
      assert_equal "unknown", @delivery.reload.status
      mail = JSON.parse(request.body)
      { body: { MessageId: "msg-1" }.to_json }
    end
    2.times { submit }
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "provider_accepted", @delivery.reload.status
    assert_equal "sent", @broadcast.reload.status
    refute @broadcast.update(subject: "Cannot edit a submitted message")
    assert_equal "msg-1", @delivery.delivery_attempt.provider_message_id
    assert_equal [ @identity.address ], mail.dig("Destination", "ToAddresses")
    assert_equal @delivery.delivery_attempt.reference, mail.fetch("EmailTags").sole.fetch("Value")
    assert_equal "studio", mail.fetch("ConfigurationSetName")
    message = mail.dig("Content", "Simple")
    assert_equal "Hi Alder", message.dig("Subject", "Data")
    headers = message.fetch("Headers").to_h { |h| h.values_at("Name", "Value") }
    assert_equal "List-Unsubscribe=One-Click", headers.fetch("List-Unsubscribe-Post")
    fields = headers.map { |name, value| "#{name}: #{value}\r\n" }.join
    sample = "From: #{@account.from_address}\r\n#{fields}" \
      "DKIM-Signature: v=1; a=rsa-sha256; d=example.test; s=demo; b=synthetic; bh=synthetic;\r\n" \
      " h=From:List-Unsubscribe:List-Unsubscribe-Post\r\n\r\n"
    output, status = Open3.capture2e(Rails.root.join("bin/check-one-click-headers").to_s,
      "example.test", "demo", "studio.example.test", stdin_data: sample)
    assert_predicate status, :success?, output
    refute_includes output, headers.fetch("List-Unsubscribe")
    url = headers.fetch("List-Unsubscribe")[1...-1]
    assert url.start_with?("https://studio.example.test/unsubscribe?token=")
    %w[Html Text].each do |part|
      body = message.dig("Body", part, "Data")
      [ @identity.address, url, @settings[:postal_address] ].each { |value| assert_includes body, value }
    end
    post URI(url).request_uri, params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    assert @identity.topic_opted_out?("notes")
    refute @identity.topic_opted_out?("events")
  end

  test "one click from a synthetic SES mailbox stops a queued follow-up on the same topic" do
    @broadcast.update!(subject: "你好，{{ contact.name }}", body_markdown: "## 本期简报 {{ contact.email }}")
    prepare_delivery
    original = nil
    stub_request(:post, ENDPOINT).to_return do |request|
      original = SyntheticMailbox.from_ses(JSON.parse(request.body))
      { body: { MessageId: "first" }.to_json }
    end
    submit
    assert_equal "provider_accepted", @delivery.reload.status
    assert SyntheticMailbox.check_one_click!(original, "marketing") if ENV["RELAYMILL_TEST_SES_DKIM"] == "1"
    mail = Mail.read_from_string(original)
    assert_equal [ @account.from_address ], mail.from
    assert_equal [ @identity.address ], mail.to
    assert_equal "你好，Alder", mail.subject
    assert_equal "List-Unsubscribe=One-Click", mail["List-Unsubscribe-Post"].value
    url = mail["List-Unsubscribe"].value[1...-1]
    assert url.start_with?("https://studio.example.test/unsubscribe?token=")
    link = URI(url)
    TestLogAudit.watch(:unsubscribe, URI.decode_www_form(link.query).to_h.fetch("token"))
    [ mail.text_part, mail.html_part ].each do |part|
      body = part.decoded.force_encoding("UTF-8")
      assert body.valid_encoding?
      assert [ "本期简报", @identity.address, url, @settings[:postal_address] ].all? { |value| body.include?(value) }
    end

    other = @broadcast.dup
    other.save!
    other.add_recipient!(contact_id: @identity.contact_id, identity_id: @identity.id)
    next_approval = schedule_broadcast(other)
    DispatchScheduledBroadcastsJob.perform_now
    queued = other.deliveries.sole
    assert_equal "claiming", queued.status
    2.times do
      post link.request_uri, params: { "List-Unsubscribe" => "One-Click" }
      assert_response :success
    end
    2.times { submit }
    assert @identity.topic_opted_out?("notes")
    refute @identity.topic_opted_out?("events")
    assert_equal 1, Broadcasts::DeliveryReport.new(@approval).unsubscribed
    assert_equal 0, Broadcasts::DeliveryReport.new(next_approval).unsubscribed
    assert_equal "suppressed", queued.reload.status
    assert_equal "unsubscribed", queued.suppression_reason
    assert_empty queued.delivery_attempts
    assert_requested :post, ENDPOINT, times: 1
  end

  test "one click attributes the retry once and keeps provider outcomes separate" do
    reject_delivery
    path = nil
    stub_request(:post, ENDPOINT).to_return do |request|
      fields = JSON.parse(request.body).dig("Content", "Simple", "Headers")
      url = fields.find { |field| field["Name"] == "List-Unsubscribe" }.fetch("Value")[1...-1]
      path = URI(url).request_uri
      { body: { MessageId: "msg-1" }.to_json }
    end
    retried = retry_rejected
    assert_not_equal @attempt.unsubscribe_digest, retried.unsubscribe_digest
    get path
    assert_response :success
    assert_equal 0, Broadcasts::DeliveryReport.new(@approval).unsubscribed
    assert_not @identity.topic_opted_out?("notes")
    post path, params: { "List-Unsubscribe" => "One-Click", attempt_id: @attempt.id }
    assert_response :success
    at = retried.reload.unsubscribed_at
    assert_predicate at, :present?
    travel 1.minute
    post path, params: { unsubscribe_all: "yes", locale: "zh-CN" }
    assert_response :success
    assert @identity.topic_opted_out?("events")
    post path, params: { "List-Unsubscribe" => "One-Click" }
    assert_select "h1", text: "All marketing email stopped"
    assert_equal at, retried.reload.unsubscribed_at
    assert_nil @attempt.reload.unsubscribed_at
    report = Broadcasts::DeliveryReport.new(@approval)
    assert_equal 1, report.unsubscribed
    assert_equal 1, report.accepted
    assert_empty report.receipts
    @attempt = retried
    with_certificate do
      post_notification(receipt("Complaint"))
      assert_response :no_content
    end
    sign_in_for_report
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select ".delivery-summary dl div", text: /Unsubscribed\s*1/
    get css_select(".delivery-summary a").find { |link| link.text == "1 unsubscribed" }["href"]
    assert_select "#delivery-report article", count: 1
    assert_select "#delivery-report article h3", text: /Complaint/
    assert_select "#delivery-report .attempt-history", count: 2
    assert_select "#delivery-report .attempt-history p", text: /Unsubscribed through this message ·/, count: 1
    assert_select "#delivery-report .attempt-history p", text: /SES notification · Complaint/, count: 1
    get css_select("#delivery-report a").find { |link| link.text == "Show only recipients with complaints" }["href"]
    assert_select "#delivery-report article", count: 1
    assert_select "#delivery-report .attempt-history", count: 2
    assert_select "#delivery-report article button", count: 0
    assert_select "#delivery-report p", text: /Showing recipients with a complaint/
    [ retried.unsubscribe_digest, URI.decode_www_form(URI(path).query).to_h.fetch("token") ].each do |value|
      refute_includes response.body, value
    end
    assert_requested :post, ENDPOINT, times: 2
  end

  test "a topic withdrawal credits the originating broadcast only, even if another link is submitted" do
    prepare_delivery
    first, _, payload = Broadcasts::SubmitDelivery.new(@delivery).claim
    first.record_response!("provider_accepted", "first")
    other = @broadcast.dup
    other.save!
    other.add_recipient!(contact_id: @identity.contact_id, identity_id: @identity.id)
    second_approval = schedule_broadcast(other)
    DispatchScheduledBroadcastsJob.perform_now
    second, _, other_payload = Broadcasts::SubmitDelivery.new(other.deliveries.sole).claim
    second.record_response!("provider_accepted", "second")
    [ payload, other_payload ].each do |message|
      url = message.dig(:content, :simple, :headers).first.fetch(:value)[1...-1]
      post URI(url).request_uri, params: { "List-Unsubscribe" => "One-Click" }
      assert_response :success
    end
    assert_equal 1, Broadcasts::DeliveryReport.new(@approval).unsubscribed
    assert_equal 0, Broadcasts::DeliveryReport.new(second_approval).unsubscribed
    assert_nil second.reload.unsubscribed_at
    assert_empty Broadcasts::DeliveryReport.new(second_approval, filter: "unsubscribed").rows
  end

  test "concurrent copies of one post store one opt-out and one attribution" do
    prepare_delivery
    attempt, _, payload = Broadcasts::SubmitDelivery.new(@delivery).claim
    url = URI(payload.dig(:content, :simple, :headers).first.fetch(:value)[1...-1])
    token = URI.decode_www_form(url.query).to_h.fetch("token")
    ready = Queue.new
    start = Queue.new
    workers = 2.times.map do
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do
          target = TopicUnsubscribe.resolve(token)
          ready << true
          start.pop
          TopicUnsubscribe.record!(target, token: token)
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    workers.each(&:value)
    assert_equal 1, ContactTopicOptOut.for_identity(@identity).count
    assert_equal 1, Suppression.for_identity(@identity).count
    assert_predicate attempt.reload.unsubscribed_at, :present?
    assert_equal 1, Broadcasts::DeliveryReport.new(@approval).unsubscribed
  end

  test "all-topics opt-out on a late link does not turn an uncertain result into acceptance" do
    prepare_delivery
    attempt, _, payload = Broadcasts::SubmitDelivery.new(@delivery).claim
    path = URI(payload.dig(:content, :simple, :headers).first.fetch(:value)[1...-1]).request_uri
    @identity.update!(address: "new-address@example.test")
    post path, params: { unsubscribe_all: "yes" }
    assert_response :success
    assert @identity.topic_opted_out?("events")
    assert_equal attempt.address_digest, Suppression.where(workspace: @workspace).sole.address_digest
    report = Broadcasts::DeliveryReport.new(@approval, filter: "unsubscribed")
    assert_equal [ @delivery ], report.rows
    assert_equal 1, report.unsubscribed
    assert_equal 0, report.accepted
    assert_equal 1, report.current["unknown"]
    assert_empty report.receipts
    post path, params: { "List-Unsubscribe" => "One-Click" }
    assert_equal 1, Broadcasts::DeliveryReport.new(@approval).unsubscribed
  end

  test "preexisting withdrawals and old links are never inferred from the last attempt" do
    prepare_delivery
    attempt, _, payload = Broadcasts::SubmitDelivery.new(@delivery).claim
    path = URI(payload.dig(:content, :simple, :headers).first.fetch(:value)[1...-1]).request_uri
    older = TopicUnsubscribe.issue(@identity, topic: "notes")
    post unsubscribe_path(token: older), params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    post path, params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    assert @identity.topic_opted_out?("notes")
    assert_nil attempt.reload.unsubscribed_at
    assert_equal 0, Broadcasts::DeliveryReport.new(@approval).unsubscribed
  end

  test "a hold during attempt creation leaves the claim subject to later withdrawal" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    hold_at_attempt { submit }
    assert_not_requested :post, ENDPOINT
    assert_equal "claiming", @delivery.reload.status
    assert_empty @delivery.delivery_attempts

    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
    2.times { submit }
    assert_suppressed
    assert_equal "unsubscribed", @delivery.suppression_reason
  end

  test "a hold during attempt creation preserves the rejected attempt on manual retry" do
    reject_delivery
    original = @attempt.attributes
    hold_at_attempt { retry_rejected }
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "failed", @delivery.reload.status
    assert_equal original, @delivery.delivery_attempts.sole.attributes
    submit
    assert_requested :post, ENDPOINT, times: 1
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "confirmed" })
    retry_rejected
    assert_equal "provider_accepted", @delivery.reload.status
    assert_equal @attempt.id, @delivery.delivery_attempt.retry_of_id
    assert_requested :post, ENDPOINT, times: 2
  end

  test "a pause after retry commit reports the recorded attempt without calling the provider" do
    reject_delivery
    sign_in_for_report
    get @report_path, params: { results: "failed" }
    input = { delivery_id: @delivery.id, attempt_id: @attempt.id, confirm: "1",
      authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    path = retry_delivery_workspace_broadcast_approval_path(@workspace, @broadcast, @approval)

    hold_at_attempt(after_commit: true) { post path, params: input }
    assert_response :see_other
    follow_redirect!
    assert_equal "unknown", @delivery.reload.status
    assert_equal @attempt.id, @delivery.delivery_attempt.retry_of_id
    assert_nil @delivery.delivery_attempt.responded_at
    assert_select "#delivery-report details[open] .attempt-history", count: 2
    assert_select "#delivery-report .retry-delivery", count: 0
    assert_select "#delivery-report [role=status]", text: /One new attempt recorded/

    post path, params: input
    follow_redirect!
    assert_select "#delivery-report [role=status]", text: /No new attempt/
    submit
    assert_equal 2, @delivery.delivery_attempts.count
    assert_requested :post, ENDPOINT, times: 1
  end

  test "a hold after attempt commit prevents submission and never replays the uncertain attempt" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    hold_at_attempt(after_commit: true) { submit }
    2.times { submit }
    assert_not_requested :post, ENDPOINT
    assert_equal "unknown", @delivery.reload.status
    attempt = @delivery.delivery_attempts.sole
    assert_equal "unknown", attempt.outcome
    assert_nil attempt.responded_at
    refute @delivery.retryable?
  end

  test "a stopped consent review detects a revoked tracking grant and a stale subscribed address before delivery" do
    bootstrap = InstanceBootstrap.create!(id: 1, operator: @user, expires_at: 1.minute.ago)
    consent = TrackingConsent.create!(marketing_permission: @identity.marketing_permissions.sole, recorded_by: @user,
      granted_at: 1.hour.ago, retain_until: 1.day.from_now, source: "private-marker")
    removed = @workspace.contacts.create!(email: "removed@example.test")
    Dir.mktmpdir do |dir|
      earlier = stopped_snapshot(dir, "earlier")
      2.times { consent.revoke!(@user) }
      revoked = stopped_snapshot(dir, "revoked")
      command = [ RbConfig.ruby, Rails.root.join("bin/compare-mcp-access").to_s,
        "--delivery-review", "--explain-updates", "--include-suppressions" ]
      old, err, status = Open3.capture3(*command, revoked, earlier)
      assert_empty err
      assert_equal 0, status.exitstatus
      refute_includes old, "tracking_consents"
      check = lambda do |source|
        out, err, result = Open3.capture3(*command, "--include-consents", source, earlier)
        assert_equal 1, result.exitstatus
        assert_empty err
        assert_includes out, "Keep dispatch paused"
        assert_includes out, "tracking_consents source_only=0 review_only=0 changed=1"
        assert_includes out, "consent_updates timestamps_only=0 decision_changed=1"
        assert_includes out, "deliveries source_only=0 review_only=0 changed=0"
        [ @identity.address, @identity.address_digest, consent.reference, consent.source, dir ].each { |value| refute_includes out, value }
        out
      end
      assert_includes check.call(revoked), "channel_identities source_only=0 review_only=0 changed=0"

      @identity.update!(address: "replacement@example.test")
      assert_not @identity.subscribed?
      assert_equal :no_permission, @identity.recipient_status(topic: "notes", version: @identity.address_version)
      @identity.marketing_permissions.create!(address_version: @identity.address_version, topic: "new",
        granted_at: 1.hour.ago, source: "private-marker", recorded_by: @user)
      removed.destroy!
      report = check.call(stopped_snapshot(dir, "later"))
      assert_includes report, "channel_identities source_only=0 review_only=1 changed=1"
      assert_includes report, "identity_updates timestamps_only=0 decision_changed=1"
      assert_includes report, "marketing_permissions source_only=1 review_only=0 changed=0"
      assert_includes report, "contact_deletions source_only=1 review_only=0 changed=0"
      refute_includes report, ContactDeletion.find_by!(workspace: @workspace, contact_id: removed.id).fingerprint
      assert_not_requested :post, ENDPOINT
    end
  ensure
    consent&.destroy!
    bootstrap&.destroy!
  end

  test "a stopped scope review finds the later topic even when the replay reused both original ids" do
    bootstrap = InstanceBootstrap.create!(id: 1, operator: @user, expires_at: 1.minute.ago)
    Dir.mktmpdir do |dir|
      withdraw = lambda do |topic|
        target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic:))
        2.times { TopicUnsubscribe.record!(target) }
      end
      withdraw.call("notes")
      earlier = stopped_snapshot(dir, "earlier")
      withdraw.call("workshops")
      later = stopped_snapshot(dir, "later")
      SQLite3::Database.open(earlier) do |db|
        SQLite3::Database.open(later, readonly: true) do |current|
          %w[contact_topic_opt_outs suppressions].each do |table|
            id = current.get_first_value("SELECT id FROM #{table} WHERE topic = 'workshops'")
            db.execute("UPDATE #{table} SET id = ? WHERE topic = 'notes'", [ id ])
          end
        end
      end
      hashes = -> { [ earlier, later ].map { |path| Digest::SHA256.file(path).hexdigest } }
      before = hashes.call
      out, err, result = Open3.capture3(RbConfig.ruby, Rails.root.join("bin/compare-mcp-access").to_s,
        "--delivery-review", "--explain-updates", "--include-suppressions", "--include-consents", "--compare-scopes", earlier, later)
      assert_equal 1, result.exitstatus
      assert_empty err
      assert_equal before, hashes.call
      assert_includes out, "suppressions source_only=0 review_only=1 changed=1"
      assert_includes out, "address_withdrawal_scopes source_only=0 review_only=1"
      assert_includes out, "contact_withdrawal_scopes source_only=0 review_only=1"
      assert_includes out, "address_block_scopes source_only=0 review_only=0 reason_changed=0"
      assert_includes out, "Keep dispatch paused"
      [ @identity.address, @identity.address_digest, "notes", "workshops", dir ].each { |value| refute_includes out, value }
      assert_not_requested :post, ENDPOINT
    end
  ensure
    bootstrap&.destroy!
  end

  test "a stopped suppression review detects withdrawals without a delivery attempt" do
    bootstrap = InstanceBootstrap.create!(id: 1, operator: @user, expires_at: 1.minute.ago)
    prepare_delivery
    Dir.mktmpdir do |dir|
      earlier = stopped_snapshot(dir, "earlier")
      target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes"))
      2.times { TopicUnsubscribe.record!(target) }
      AddressSuppression.create!(workspace: @workspace, address_digest: @identity.address_digest, channel_type: "email", reason: "manual")
      later = stopped_snapshot(dir, "later")
      command = [ RbConfig.ruby, Rails.root.join("bin/compare-mcp-access").to_s, "--delivery-review" ]
      report, err, status = Open3.capture3(*command, later, earlier)
      assert_empty err
      assert_includes report, "deliveries source_only=0 review_only=0 changed=0"
      out, err, result = Open3.capture3(*command, "--include-suppressions", later, earlier)
      assert_equal 1, result.exitstatus
      assert_empty err
      assert_includes out, "Keep dispatch paused"
      %w[address_suppressions suppressions contact_topic_opt_outs].each do |table|
        assert_includes out.lines(chomp: true), "#{table} source_only=1 review_only=0 changed=0"
      end
      assert_equal 1, status.exitstatus
      assert_includes out, "delivery_attempts source_only=0 review_only=0 changed=0"
      assert_includes out, "source_email awaiting_submission=1 unconfirmed=0"
      # Recreate only the insertion times on an isolated copy.
      replayed = stopped_snapshot(dir, "replayed")
      SQLite3::Database.open(replayed) do |db|
        db.execute("UPDATE address_suppressions SET created_at = '2001-01-01', updated_at = '2001-01-01'")
      end
      detail, err, result = Open3.capture3(*command, "--explain-updates", "--include-suppressions", later, replayed)
      assert_equal 1, result.exitstatus
      assert_empty err
      assert_includes detail, "address_block_updates timestamps_only=1 decision_changed=0"
      assert_includes detail, "address_withdrawal_updates timestamps_only=0 decision_changed=0"
      assert_includes detail, "contact_withdrawal_updates timestamps_only=0 decision_changed=0"
      assert_includes detail, "Keep dispatch paused"
      refute_includes detail, @identity.address_digest
      [ @identity.address, @identity.address_digest, dir ].each { |value| refute_includes out, value }
    end
  ensure
    bootstrap&.destroy!
  end

  test "a stopped review distinguishes a pending claim from a held attempt and later feedback" do
    bootstrap = InstanceBootstrap.create!(id: 1, operator: @user, expires_at: 1.minute.ago)
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    Dir.mktmpdir do |dir|
      waiting = stopped_snapshot(dir, "waiting")
      hold_at_attempt(after_commit: true) { submit }
      @attempt = @delivery.delivery_attempts.sole
      held = stopped_snapshot(dir, "held")
      review = lambda do |source, restored|
        out, err, status = Open3.capture3(RbConfig.ruby, Rails.root.join("bin/compare-mcp-access").to_s,
          "--delivery-review", "--explain-updates", source, restored)
        assert_equal 1, status.exitstatus
        assert_empty err
        assert_includes out, "Keep dispatch paused"
        [ @attempt.reference, @identity.address, @attempt.topic_arn, @attempt.address_digest ].each do |value|
          refute_includes out, value
        end
        out
      end
      first = review.call(held, waiting)
      assert_includes first, "delivery_updates updated_at_only=0 status_changed=1 other_changed=0"
      assert_includes first, "source_email awaiting_submission=0 unconfirmed=1"
      assert_includes first, "review_email awaiting_submission=1 unconfirmed=0"
      assert_includes first, "delivery_attempts source_only=1 review_only=0 changed=0"
      with_certificate do
        post_notification(receipt("Delivery"))
        assert_response :no_content
      end
      assert_equal "unknown", @attempt.reload.outcome
      assert_equal "delivered", @delivery.reload.status
      settled = review.call(stopped_snapshot(dir, "settled"), held)
      assert_includes settled, "delivery_updates updated_at_only=0 status_changed=1 other_changed=0"
      assert_includes settled, "source_email awaiting_submission=0 unconfirmed=0"
      assert_includes settled, "review_email awaiting_submission=0 unconfirmed=1"
      assert_includes settled, "delivery_receipts source_only=1 review_only=0 changed=0"
      assert_includes settled, "delivery_attempts source_only=0 review_only=0 changed=1"
    end
    assert_not_requested :post, ENDPOINT
  ensure
    bootstrap&.destroy!
  end

  test "restore review holds a due schedule even without a separate pause" do
    prior = ENV.delete("RELAYMILL_PAUSE_DISPATCH")
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    approval = schedule_broadcast
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    DispatchScheduledBroadcastsJob.perform_now
    Broadcasts::Schedule.new(approval).start_if_due!(Time.current)
    assert_equal "scheduled", approval.reload.schedule_state
    assert_empty @broadcast.deliveries
    assert_not_requested :post, ENDPOINT
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
    ENV["RELAYMILL_PAUSE_DISPATCH"] = prior
  end

  test "restore review holds an existing claim even with an explicit zero pause" do
    prior = ENV["RELAYMILL_PAUSE_DISPATCH"]
    review = ENV["RELAYMILL_RESTORE_REVIEW"]
    prepare_delivery
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
    assert Broadcasts.dispatch_paused?
    submit
    Broadcasts::SubmitDelivery.call(@delivery)
    assert_equal "claiming", @delivery.reload.status
    assert_nil @delivery.delivery_attempt
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
    ENV["RELAYMILL_RESTORE_REVIEW"] = "0"
    submit
    assert_suppressed
    assert_equal "unsubscribed", @delivery.suppression_reason
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = review
    ENV["RELAYMILL_PAUSE_DISPATCH"] = prior
  end

  test "a recovery pause preserves a due schedule until dispatch resumes" do
    approval = BroadcastApproval.submit!(@broadcast, @user)
    assert_equal :ok, approval.decide!(@user, "approved")
    schedule = Broadcasts::Schedule.new(approval)
    assert_equal :ok, schedule.register!(@user)
    with_dispatch_pause do
      DispatchScheduledBroadcastsJob.perform_now
      schedule.start_if_due!(Time.current)
      assert_equal "scheduled", approval.reload.schedule_state
      assert_empty @broadcast.deliveries
    end
    DispatchScheduledBroadcastsJob.perform_now
    assert_equal "claiming", @broadcast.deliveries.sole.status
    assert_not_requested :post, ENDPOINT
  end

  test "a recovery pause leaves claims untouched and later withdrawals still win" do
    prepare_delivery
    with_dispatch_pause do
      submit
      Broadcasts::SubmitDelivery.call(@delivery)
      assert_equal "claiming", @delivery.reload.status
      assert_nil @delivery.delivery_attempt
      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
    end
    submit
    assert_suppressed
    assert_equal "unsubscribed", @delivery.suppression_reason
  end

  test "unconfigured approvals never turn into marketing claims" do
    @settings[:enabled] = false
    prepare_delivery
    @settings[:enabled] = true
    submit
    assert_equal "claiming", @delivery.reload.status
    assert_nil @delivery.delivery_attempt
    assert_not_requested :post, ENDPOINT
  end

  test "operator sees actionable local findings without disclosing settings or changing submission eligibility" do
    bootstrap = InstanceBootstrap.create!(id: 1, operator: @user, expires_at: 1.minute.ago)
    get new_session_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
    path = workspace_ses_channel_path(@workspace)
    get path
    assert_select "#marketing-check li", count: 1, text: /signing certificates/
    profile = Broadcasts::MarketingProfile.for(@account)
    @settings[:signing_certificates] = { "synthetic-url" => "private-fixture" }
    assert_equal profile, Broadcasts::MarketingProfile.for(@account)
    get path
    assert_select "#marketing-check p", text: /passed the local checks/
    [ @settings[:configuration_set], @settings[:topic_arn], @settings[:postal_address], @settings[:public_origin],
      "synthetic-url", "private-fixture" ].each do |value|
      refute_includes css_select("#marketing-check").sole.text, value
    end
    @user.update!(locale: "zh-CN")
    @settings.merge!(channel_revision: "outdated", postal_address: nil, dkim_headers_verified: false,
      public_origin: "https://studio.example.test/path", configuration_set: "has spaces", topic_arn: "wrong region")
    get path
    assert_select "#marketing-check li", count: 6
    assert_select "#marketing-check li", text: /最新保存的通道/
    assert_select "#marketing-check li", text: /DKIM/
    assert_raises(BroadcastApproval::InvalidSubmission) { Broadcasts::MarketingProfile.for(@account) }
    @settings[:enabled] = false
    get path
    assert_select "#marketing-check li", count: 1, text: /未启用营销投递/
    assert_nil Broadcasts::MarketingProfile.for(@account)
    assert_not_requested :any, %r{https://email\..*amazonaws\.com/}
  ensure
    bootstrap&.destroy!
  end

  test "unverified postal or signing settings and untrusted origins fail closed" do
    [ { postal_address: "" }, { postal_address: "YOUR POSTAL ADDRESS" }, { public_origin: "http://studio.example.test" },
      { public_origin: "https://a.example.test/other" }, { dkim_headers_verified: false }, { postal_address_verified: false },
      { workspace_id: -1 }, { channel_revision: "old" } ].each do |change|
      original = @settings.dup
      @settings.merge!(change)
      assert_raises(BroadcastApproval::InvalidSubmission) { BroadcastApproval.submit!(@broadcast, @user) }
      @settings.replace(original)
    end
    assert_not_requested :post, ENDPOINT
  end

  test "a separate reviewer policy holds self approved schedules, old claims" do
    rule = Object.new
    rule.define_singleton_method(:separate_reviewer?) { |_| true }
    rules = RelayMill::ExtensionRegistry.new
    rules.register(:review, rule)
    @approval = schedule_broadcast
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      DispatchScheduledBroadcastsJob.perform_now
      assert_empty @broadcast.deliveries
      assert_equal "scheduled", @approval.reload.schedule_state
    end
    DispatchScheduledBroadcastsJob.perform_now
    @delivery = @broadcast.deliveries.sole
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      submit
      assert_empty @delivery.delivery_attempts
      assert_equal "suppressed", @delivery.reload.status
      assert_not_requested :post, ENDPOINT
    end
  end

  test "a refused attempt stays recorded when a second reviewer is newly required" do
    reject_delivery
    rules = RelayMill::ExtensionRegistry.new
    rules.register(:unavailable, Object.new)
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      sign_in_for_report
      get @report_path
      assert_select ".retry-delivery", count: 0
      assert_nil retry_rejected
      assert_equal @attempt, @delivery.reload.delivery_attempts.sole
      assert_equal "failed", @delivery.status
      assert_requested :post, ENDPOINT, times: 1
    end
  end

  test "one review policy read governs the entire refusal report until the next refresh" do
    reject_delivery
    sign_in_for_report
    rules = RelayMill::ExtensionRegistry.new
    calls = []
    rule = Object.new
    rule.define_singleton_method(:separate_reviewer?) { |id| calls << id; calls.size.odd? }
    rules.register(:review, rule)
    stub_const(RelayMill::Reviews, :DecisionRules, rules) do
      get @report_path
      assert_select "#delivery-report[data-review-blocked=true]"
      assert_select ".retry-delivery", count: 0
      assert_equal [ @workspace.id ], calls

      get @report_path, headers: { "X-RelayMill-Report" => "refresh" }
      assert_select "#delivery-report[data-review-blocked=false] .retry-delivery"
      assert_equal [ @workspace.id ] * 2, calls
      assert_nil retry_rejected
      assert_equal @attempt, @delivery.reload.delivery_attempts.sole
      assert_requested :post, ENDPOINT, times: 1
    end
  end

  test "a claimed studio letter cannot inherit approval for the previous layout" do
    stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("previous layout")) do
      prepare_delivery
    end
    submit
    assert_equal "superseded", @approval.reload.status
    assert_suppressed
  end

  test "an earlier layout keeps review and revocation available without offering a new schedule" do
    @approval = BroadcastApproval.submit!(@broadcast, @user)
    sign_in_for_report
    stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("new layout")) do
      get @report_path
      assert_select "[role=alert]", text: /letter layout has changed/
      assert_select "form[action=?]", approve_workspace_broadcast_approval_path(@workspace, @broadcast, @approval), count: 0
    end
    assert_equal :ok, @approval.decide!(@user, "approved")
    action = schedule_workspace_broadcast_approval_path(@workspace, @broadcast, @approval)
    get @report_path
    assert_select "form[action=?]", action
    stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("new layout")) do
      @user.update!(locale: "zh-CN")
      get @report_path
      assert_select "[role=alert]", text: /邮件版式已变更/
      assert_select "form[action=?]", action, count: 0
      assert_select "form[action=?]", revoke_workspace_broadcast_approval_path(@workspace, @broadcast, @approval)
      assert_equal "approved", @approval.reload.status
      assert_nil @approval.schedule_state
    end
    assert_not_requested :post, ENDPOINT
  end

  test "an earlier layout keeps the refusal visible without offering a retry on refresh" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :temporary).run { submit }
    sign_in_for_report
    get @report_path, params: { results: "failed" }
    assert_select ".retry-delivery"
    stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("new layout")) do
      { "en" => /letter layout has changed/, "zh-CN" => /邮件版式已变更/ }.each do |locale, warning|
        @user.update!(locale:)
        [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
          get @report_path, params: { results: "failed" }, headers: headers
          assert_select "#delivery-report .report-data [role=alert]", text: warning
          assert_select ".delivery-rows article p", text: /Retry is unavailable|无法重试/
          assert_select ".attempt-history p", text: /SMTP-451/
          assert_select ".retry-delivery", count: 0
        end
      end
      assert_equal "approved", @approval.reload.status
      assert_equal 1, @delivery.delivery_attempts.count
    end
  end

  test "an earlier layout does not cancel a saved schedule on a read or make a rollback safe" do
    @approval = schedule_broadcast
    sign_in_for_report
    with_dispatch_pause do
      stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("new layout")) do
        refute @approval.matches_draft?
        { "en" => /Rolling back/, "zh-CN" => /回退/ }.each do |locale, warning|
          @user.update!(locale:)
          get @report_path
          assert_select ".guide-warning", count: 0
          assert_select "#delivery-report .report-data p", text: warning
          assert_select "form[action=?]", revoke_workspace_broadcast_approval_path(@workspace, @broadcast, @approval)
        end
      end
      assert_equal "scheduled", @approval.reload.schedule_state
      assert_equal "approved", @approval.status
      assert @approval.matches_draft?
      get @report_path
      assert_select ".guide-warning"
      assert_select "#delivery-report .report-data p", text: "已排期"
      assert_equal :ok, @approval.revoke!(@user)
      get @report_path
      assert_select "#delivery-report .report-data p", text: "排期已失效"
    end
    assert_empty @broadcast.deliveries
    assert_not_requested :post, ENDPOINT
  end

  test "an earlier layout revision has no effect on a plain text approval" do
    @broadcast.update!(email_format: "plain_text")
    @approval = schedule_broadcast
    sign_in_for_report
    stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("new layout")) do
      assert @approval.matches_draft?
      get @report_path
      assert_select "#delivery-report .report-data p", text: "Scheduled"
      assert_select "#delivery-report [role=alert]", count: 0
    end
    assert_empty @broadcast.deliveries
    assert_not_requested :post, ENDPOINT
  end

  test "revised footer supersedes approval before the network boundary" do
    prepare_delivery
    @settings[:postal_address] = "45 Park Lane, River City"
    submit
    assert_equal "superseded", @approval.reload.status
    assert_suppressed
  end

  test "withdrawal after claim blocks a worker" do
    prepare_delivery
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
    submit
    assert_suppressed
    assert_equal "unsubscribed", @delivery.suppression_reason
  end

  test "a new address never receives the old claim" do
    prepare_delivery
    @identity.update!(address: "new@example.test")
    submit
    assert_suppressed
  end

  test "a global suppression after scheduling wins over the approved list" do
    prepare_delivery
    AddressSuppression.for_identity(@identity).create!(reason: "hard_bounce")
    submit
    assert_suppressed
    assert_equal "suppressed", @broadcast.reload.status
  end

  test "a changed personal field or changed sender cannot inherit approval" do
    prepare_delivery
    @identity.contact.update!(name: "Revised")
    submit
    assert_suppressed
    assert_equal "superseded", @approval.reload.status
  end

  test "an unverified sender revision and an enclosing transaction prevent submission" do
    prepare_delivery
    ApplicationRecord.transaction do
      assert_raises(OutboundCalls::OpenTransaction) { Broadcasts::SubmitDelivery.call(@delivery) }
    end
    assert_equal "claiming", @delivery.reload.status
    @account.update!(credentials: { "access_key_id" => SecureRandom.hex(10), "secret_access_key" => SecureRandom.hex(20) })
    submit
    assert_suppressed
  end

  test "an unreadable response holds only its recipient and signed feedback can settle it later" do
    add_sample(1)
    add_sample(2)
    schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    first, second, third = @broadcast.deliveries.order(:id)
    marker = SecureRandom.hex(20)
    TestLogAudit.watch(:ses_response, marker)
    stub_request(:post, ENDPOINT).to_return({ body: %({"MessageId":"#{marker}) },
      { body: { MessageId: { detail: marker } }.to_json }, { body: { MessageId: "accepted-third" }.to_json })
    2.times { submit }
    [ first, second ].each do |delivery|
      assert_equal "unknown", delivery.reload.status
      refute delivery.retryable?
      attempt = delivery.delivery_attempts.sole
      assert attempt.responded_at
      assert_equal "unknown", attempt.outcome
      assert_nil attempt.provider_message_id
      assert_nil attempt.rejection_code
    end
    assert_equal "provider_accepted", third.reload.status
    assert_equal "accepted-third", third.delivery_attempts.sole.provider_message_id
    @attempt = first.delivery_attempts.sole
    @identity = ChannelIdentity.find(first.channel_identity_id)
    with_certificate do
      [ " ", "bad\nid", "x" * 257, 42 ].each do |id|
        post_notification(receipt("Delivery").deep_merge("mail" => { "messageId" => id }))
        assert_response :unprocessable_content
      end
      assert_empty @attempt.delivery_receipts
      assert_equal "unknown", first.reload.status
      2.times do
        post_notification(receipt("Delivery"), id: "confirmed-once")
        assert_response :no_content
      end
    end
    submit
    assert_equal "delivered", first.reload.status
    assert_equal "msg-1", @attempt.reload.provider_message_id
    assert_equal 1, @attempt.delivery_receipts.count
    assert_equal "unknown", second.reload.status
    assert_requested :post, ENDPOINT, times: 3
  end

  test "a reused SES identifier cannot overwrite its owner or interrupt the remaining submissions" do
    add_sample(1)
    add_sample(2)
    schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    first, second, third = @broadcast.deliveries.order(:id)
    replies = %w[original-id original-id third-id].map { |id| { body: { MessageId: id }.to_json } }
    stub_request(:post, ENDPOINT).to_return(*replies)
    2.times { submit }
    assert_equal "provider_accepted", first.reload.status
    assert_equal "original-id", first.delivery_attempts.sole.provider_message_id
    assert_equal "unknown", second.reload.status
    refute second.retryable?
    @attempt = second.delivery_attempts.sole
    assert_nil @attempt.provider_message_id
    assert @attempt.responded_at
    assert_equal "unknown", @attempt.outcome
    assert_equal "provider_accepted", third.reload.status
    assert_equal "third-id", third.delivery_attempts.sole.provider_message_id
    @identity = ChannelIdentity.find(second.channel_identity_id)
    with_certificate do
      post_notification(receipt("Delivery").deep_merge("mail" => { "messageId" => "original-id" }))
      assert_response :unprocessable_content
      assert_equal "unknown", second.reload.status
      post_notification(receipt("Delivery").deep_merge("mail" => { "messageId" => "corrected-id" }))
      assert_response :no_content
      assert_equal "delivered", second.reload.status
    end
    assert_equal "original-id", first.delivery_attempts.sole.provider_message_id
    assert_equal "corrected-id", @attempt.reload.provider_message_id
    assert_requested :post, ENDPOINT, times: 3
  end

  test "a refusal with a conflicting status never opens a retry" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(status: 429, headers: { "x-amzn-errortype" => "MessageRejected" },
      body: { message: "Inconsistent" })
    2.times { submit }
    refute @delivery.reload.retryable?
    assert_nil @delivery.delivery_attempts.sole.rejection_code
    assert_requested :post, ENDPOINT, times: 1
  end

  test "empty SDK acceptance evidence leaves the attempt unresolved" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: {})
    2.times { submit }
    assert_equal "unknown", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "revocation after the due check cancels the pending submission" do
    prepare_delivery
    @approval.revoke!(@user)
    submit
    assert_suppressed
  end

  test "incomplete network attempts stay unknown when the worker restarts" do
    prepare_delivery
    assert Broadcasts::SubmitDelivery.new(@delivery).claim
    submit
    assert_equal "unknown", @delivery.reload.status
    assert_nil @delivery.delivery_attempt.responded_at
    assert_not_requested :post, ENDPOINT
  end

  test "transport timeout cannot be retried by schedule or submission replay" do
    @broadcast.update!(email_format: "plain_text")
    prepare_delivery
    stub_request(:post, ENDPOINT).with { |request| !JSON.parse(request.body).dig("Content", "Simple", "Body").key?("Html") }.to_timeout
    2.times { submit }
    assert_equal "unknown", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "a server error leaves acceptance uncertain" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return(status: 503)
    2.times { submit }
    assert_equal "unknown", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "a preparation failure has a result but no submission or retry action" do
    prepare_delivery
    @delivery.update!(status: "failed")
    sign_in_for_report
    @user.update!(locale: "zh-CN")
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select "#delivery-summary p", text: "已尝试投递 0 人"
    assert_select "#delivery-summary p", text: /尝试前失败 1 人/
    get @report_path, params: { results: "failed" }
    assert_select "#delivery-report p", text: "已尝试投递 0 人"
    assert_select "#delivery-report p", text: /尝试前失败 1 人/
    assert_select "#delivery-report p", text: /失败本身不代表已获重发授权/
    assert_select "#delivery-report details[open] p", text: "当前显示状态为「失败」的收件人。"
    assert_select "#delivery-report article p", text: "提交前失败。"
    assert_select "#delivery-report .attempt-history, #delivery-report .retry-delivery", count: 0
    assert_not_requested :post, ENDPOINT
  end

  test "a definite rejection records failure without automatic retries" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(status: 400, body: { message: "Rejected" })
    2.times { submit }
    assert_equal "failed", @delivery.reload.status
    sign_in_for_report
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select ".delivery-summary dl div", text: /Failed\s*1/
    get css_select(".delivery-summary a").find { |link| link.text == "1 failed" }["href"]
    assert_select "#delivery-report p", text: "Showing recipients whose current status is failed."
    assert_select "#delivery-report p", text: /Failed before an attempt/, count: 0
    assert_select "#delivery-report details[open] article h3", text: /Failed/
    assert_requested :post, ENDPOINT, times: 1
  end

  test "retry requires an explicit confirmation and retains both attempts for the original approved recipient" do
    reject_delivery
    sign_in_for_report
    get @report_path, params: { results: "failed" }
    assert_select ".retry-delivery input[name=confirm][required]"
    assert_select "#delivery-report p", text: /Refusal · MessageRejected/
    refute_includes response.body, "private provider detail"
    @user.update!(locale: "zh-CN")
    get @report_path, params: { results: "failed" }
    assert_select ".retry-delivery input[name=confirm][required]"
    assert_select ".retry-delivery label", text: /我授权为联系人 ##{@delivery.contact_id} 再尝试一次/
    assert_select ".retry-delivery input[type=submit][value=?]", "重试此次投递"
    assert_select "#delivery-report p", text: /拒绝原因 · MessageRejected/
    get @report_path, params: { attempt: @attempt.id }
    assert_select "#delivery-report a[href='#report-attempt']", text: "按尝试编号查找"
    assert_select ".attempt-history mark", text: "尝试 ##{@attempt.id}"
    assert_select "#delivery-report p", text: /统计仍覆盖整张审批单/
    assert_select ".retry-delivery", count: 0
    @user.update!(locale: "en")
    @retry_params = { delivery_id: @delivery.id, attempt_id: @attempt.id,
      authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    path = retry_delivery_workspace_broadcast_approval_path(@workspace, @broadcast, @approval)
    post path, params: @retry_params
    assert_response :unprocessable_content
    @retry_params[:confirm] = "1"
    post path, params: @retry_params.merge(delivery_id: -1)
    assert_response :not_found
    post path, params: @retry_params.merge(attempt_id: -1)
    follow_redirect!
    assert_select "#delivery-report [role=status]", text: /No new attempt/
    assert_requested :post, ENDPOINT, times: 1
    stub_request(:post, ENDPOINT).to_return do |request|
      mail = JSON.parse(request.body)
      assert_equal [ @identity.address ], mail.dig("Destination", "ToAddresses")
      assert_equal 0, ApplicationRecord.connection_pool.with_connection(&:open_transactions)
      assert_equal "unknown", @delivery.reload.status
      assert_equal 2, @delivery.delivery_attempts.count
      assert_equal @delivery.delivery_attempt.reference, mail.fetch("EmailTags").sole.fetch("Value")
      { body: { MessageId: "second" }.to_json }
    end
    post path, params: @retry_params
    assert_response :see_other
    follow_redirect!
    assert_select "#delivery-report [role=status]", text: /One new attempt recorded/
    assert_select "#delivery-report details[open] .attempt-history", count: 2
    assert_select "#delivery-report p", text: "Retry of ##{@attempt.id} authorized by user ##{@user.id}"
    assert_select "#delivery-report .retry-delivery", count: 0
    assert_equal @delivery, @broadcast.deliveries.sole
    assert_equal "provider_accepted", @delivery.reload.status
    assert_equal "failed", @attempt.reload.outcome
    second = @delivery.delivery_attempt
    assert_equal [ @attempt.id, @user.id, "second" ], [ second.retry_of_id, second.authorized_by_id, second.provider_message_id ]
    refute_equal @attempt.reference, second.reference
    get @report_path, params: { attempt: @attempt.id }, headers: { "X-RelayMill-Report" => "refresh" }
    assert_select "#delivery-report details[open] .attempt-history", count: 2
    assert_select ".attempt-history mark", text: "Attempt ##{@attempt.id}", count: 1
    assert_select "#delivery-report article h3", text: /Accepted by SES/
    post path, params: @retry_params
    follow_redirect!
    assert_select "#delivery-report [role=status]", text: /No new attempt/
    submit
    assert_requested :post, ENDPOINT, times: 2
  end

  test "neither an unknown nor a generic failure qualifies as a confirmed rejection" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return(status: 400)
    submit
    @attempt = @delivery.reload.delivery_attempt
    assert_nil @attempt.rejection_code
    assert_nil retry_rejected
    assert_equal "failed", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "the original authority and recipient must both remain valid" do
    reject_delivery
    membership = @workspace.memberships.find_by!(user: @user)
    sign_in_for_report
    get @report_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    [ [ "viewer", true ], [ "admin", false ], [ "editor", false ] ].each do |role, approver|
      membership.update!(role: role, approver: approver)
      get @report_path
      assert_select ".retry-delivery", count: 0
      post retry_delivery_workspace_broadcast_approval_path(@workspace, @broadcast, @approval),
        params: { delivery_id: @delivery.id, attempt_id: @attempt.id, confirm: "1", authenticity_token: token }
      assert_response :forbidden
      assert_raises(BroadcastApproval::Forbidden) { retry_rejected }
    end
    membership.update!(role: "editor", approver: true)
    with_dispatch_pause do
      get @report_path
      assert_select ".retry-delivery", count: 0
      assert_nil retry_rejected
    end
    AddressSuppression.create!(workspace: @workspace, address_digest: @identity.address_digest, channel_type: "email", reason: "manual")
    assert_nil retry_rejected
    AddressSuppression.where(workspace: @workspace).delete_all
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
    assert_nil retry_rejected
    assert_equal "failed", @delivery.reload.status
    assert_equal @attempt, @delivery.delivery_attempts.sole
    assert_requested :post, ENDPOINT, times: 1
  end

  test "another workspace administrator cannot retry even with the original identifiers" do
    reject_delivery
    other = Workspace.create!(name: "Other")
    outsider = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(18))
    other.memberships.create!(user: outsider, role: "admin", approver: true)
    assert_raises(BroadcastApproval::Forbidden) do
      Broadcasts::SubmitDelivery.retry_failed(@delivery, attempt_id: @attempt.id, user: outsider)
    end
    assert_requested :post, ENDPOINT, times: 1
  ensure
    other&.destroy!
    outsider&.destroy!
  end

  test "superseded approvals cannot authorize a retry" do
    reject_delivery
    @settings[:public_origin] = "https://changed.example.test"
    assert_nil retry_rejected
    assert_equal "superseded", @approval.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "revocation blocks a previously eligible retry" do
    reject_delivery
    assert_equal :ok, @approval.revoke!(@user)
    assert_nil retry_rejected
    assert_equal "failed", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "concurrent retries and an old browser submission cannot retry a later rejection" do
    reject_delivery
    ready = Concurrent::CountDownLatch.new(2)
    threads = 2.times.map do
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do
          delivery = Delivery.find(@delivery.id)
          ready.count_down
          raise "retry stalled" unless ready.wait(5)
          Broadcasts::SubmitDelivery.retry_failed(delivery, attempt_id: @attempt.id, user: @user)
        end
      end
    end
    second = threads.map(&:value).compact.sole
    assert_equal "failed", second.outcome
    assert_nil retry_rejected
    submit
    assert_requested :post, ENDPOINT, times: 2
    stub_request(:post, ENDPOINT).to_timeout
    third = Broadcasts::SubmitDelivery.retry_failed(@delivery, attempt_id: second.id, user: @user)
    assert_equal "unknown", third.outcome
    assert_nil Broadcasts::SubmitDelivery.retry_failed(@delivery, attempt_id: third.id, user: @user)
    2.times { submit }
    assert_equal [ nil, @attempt.id, second.id ], @delivery.delivery_attempts.pluck(:retry_of_id)
    assert_requested :post, ENDPOINT, times: 3
  end

  test "only verified delivery notifications admit a new permissioned member once" do
    prepare_delivery
    @attempt, = Broadcasts::SubmitDelivery.new(@delivery).claim
    sequence = @workspace.sequences.create!(name: "New readers")
    version = SequenceVersion.submit!(sequence, @user, attributes: { source_account_id: @account.id, source_topic: "notes",
      starts_at: 1.day.ago, until_revoked: true, period_hours: 24, period_limit: 1 }, steps: [
        { channel_account_id: @account.id, subject: "Next", topic: "notes", body_markdown: "Hello",
          email_format: "plain_text", offset_minutes: 30 }
      ])
    assert_equal :ok, version.decide!(@user, "approved")
    travel 2.seconds do
      with_certificate do
        event = receipt("Delivery")
        event["delivery"]["timestamp"] = Time.current.iso8601
        post_notification(event) { |body| body["Signature"] = "invalid" }
        assert_response :forbidden
        assert_empty sequence.enrollments
        post_notification(receipt("Send"))
        assert_response :no_content
        assert_empty sequence.enrollments
        2.times { post_notification(event) }
        assert_response :no_content
        assert_equal "running", sequence.enrollments.sole.status
        assert_equal @identity.id, sequence.enrollments.sole.channel_identity_id
        post_notification(receipt("Complaint"))
        assert_equal "stopped", sequence.enrollments.sole.status
        assert_equal 1, sequence.reload.used
        assert_not_requested :post, ENDPOINT
      end
    end
  end

  test "a signed late acceptance contradicting a rejection holds the original delivery" do
    reject_delivery
    with_certificate do
      post_notification(receipt("Send"))
      assert_response :no_content
    end
    assert_nil retry_rejected
    assert_equal "failed", @attempt.reload.outcome
    assert_equal "provider_accepted", @delivery.reload.status
    assert_equal 1, Broadcasts::DeliveryReport.new(@approval).accepted
    assert_requested :post, ENDPOINT, times: 1
  end

  test "verified feedback on two references counts one recipient and never clears a prior complaint" do
    reject_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "second" })
    second = retry_rejected
    with_certificate do
      post_notification(receipt("Delivery"))
      assert_response :no_content
      post_notification(receipt("Complaint"))
      assert_response :no_content
      @attempt = second
      event = receipt("Delivery")
      event["mail"]["messageId"] = "second"
      post_notification(event)
      assert_response :no_content
    end
    assert_equal "complained", @delivery.reload.status
    assert AddressSuppression.for_identity(@identity).exists?
    report = Broadcasts::DeliveryReport.new(@approval)
    assert_equal 1, report.accepted
    assert_equal({ "delivered" => 1, "complained" => 1 }, report.receipts)
    assert_equal 2, report.rows.sole.delivery_attempts.size
    assert_includes report.available_filters, [ "accepted", 1 ]
    accepted = Broadcasts::DeliveryReport.new(@approval, filter: "accepted")
    assert_equal "accepted", accepted.filter
    assert_equal "complained", accepted.rows.sole.status
    assert_equal 2, accepted.rows.sole.delivery_attempts.size
    assert_requested :post, ENDPOINT, times: 2
  end

  test "paused recipient report explains a temporary SMTP refusal and ignores a previously opened retry" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :temporary).run { submit }
    @attempt = @delivery.reload.delivery_attempt
    sign_in_for_report
    get @report_path, params: { results: "failed" }
    assert_select ".retry-delivery input[name=confirm][required]"
    token = css_select('meta[name="csrf-token"]').sole["content"]

    with_dispatch_pause do
      post retry_delivery_workspace_broadcast_approval_path(@workspace, @broadcast, @approval),
        params: { delivery_id: @delivery.id, attempt_id: @attempt.id, confirm: "1", authenticity_token: token }
      assert_response :see_other
      follow_redirect!
      assert_select "#delivery-report [role=status]", text: /No new attempt/
      assert_select ".retry-delivery", count: 0
      assert_select ".attempt-history p", text: "Refusal · SMTP-451"
      assert_select ".delivery-rows article p", text: /Dispatch is paused\. Retries are disabled\./
      @user.update!(locale: "zh-CN")
      get @report_path, params: { results: "failed" }
      assert_select ".delivery-rows[open] article p", text: "已停发，当前无法重试。请向 SMTP 核实拒绝原因。"
      assert_select ".attempt-history p", text: "拒绝原因 · SMTP-451"
      assert_select ".retry-delivery", count: 0
      assert_equal [ @attempt.id ], @delivery.reload.delivery_attempts.pluck(:id)
    end

    LocalSmtp.new(@smtp).run { assert retry_rejected }
    with_dispatch_pause do
      get @report_path
      assert_select ".attempt-history", count: 2
      assert_select ".attempt-history p", text: "重试了尝试 ##{@attempt.id}，由用户 ##{@user.id} 授权"
      assert_select ".delivery-rows article h3", text: /SMTP 已受理/
      assert_select ".delivery-rows article p", text: /已停发，当前无法重试/, count: 0
      assert_select ".retry-delivery", count: 0
    end
  end

  test "paused recipient report keeps an unknown SMTP result separate from a refusal" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :unexpected, quit: :temporary).run { submit }
    sign_in_for_report
    with_dispatch_pause do
      get @report_path, params: { results: "unconfirmed" }
      assert_select "#delivery-report [role=status]", text: /awaiting confirmation/
      assert_select ".attempt-history p", text: /Inconclusive/
      assert_select ".delivery-rows article p", text: /Retries are disabled|Refusal/, count: 0
      assert_select ".retry-delivery", count: 0
    end
  end

  test "paused recipient report keeps a permanent SMTP refusal ineligible" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :reject, quit: :disconnect).run { submit }
    sign_in_for_report
    with_dispatch_pause do
      get @report_path, params: { results: "failed" }
      assert_select ".delivery-rows article p", text: "Retry unavailable. Verify the result with the provider."
      assert_select ".delivery-rows article p", text: /Retries are disabled/, count: 0
      assert_select ".retry-delivery", count: 0
    end
  end

  test "paused recipient report shows the pause for a confirmed SES refusal without provider details" do
    reject_delivery
    sign_in_for_report
    with_dispatch_pause do
      get @report_path, params: { results: "failed" }
      assert_select ".delivery-rows article p", text: /Dispatch is paused\. Retries are disabled\./
      assert_select ".attempt-history p", text: "Refusal · MessageRejected"
      assert_select ".retry-delivery", count: 0
      refute_includes response.body, "private provider detail"
    end
  end

  test "SMTP QUIT disconnect does not erase a temporary DATA refusal or authorize a second job" do
    use_smtp
    prepare_delivery
    server = LocalSmtp.new(@smtp, reply: :temporary, quit: :disconnect).run { 2.times { submit } }
    assert_equal 1, server.connections
    @attempt = @delivery.reload.delivery_attempt
    assert_equal "failed", @delivery.status
    assert_equal "SMTP-451", @attempt.rejection_code
    assert @attempt.confirmed_rejection?
    assert_equal 1, @delivery.delivery_attempts.count

    LocalSmtp.new(@smtp, quit: :temporary).run { assert retry_rejected }
    second = @delivery.reload.delivery_attempt
    assert_equal [ @attempt.id, @user.id ], [ second.retry_of_id, second.authorized_by_id ]
    assert_equal "provider_accepted", @delivery.status
    assert_nil second.rejection_code
    assert_nil retry_rejected
    assert_equal 2, @delivery.delivery_attempts.count
  end

  test "retry history distinguishes SMTP acceptance from a refusal with no retry" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :temporary).run { submit }
    @attempt = @delivery.reload.delivery_attempt
    sign_in_for_report
    get @report_path
    assert_select "#delivery-report a", text: "Show only recipients with retries", count: 0
    assert_select "#delivery-report a[href*='results=accepted']", count: 0
    get @report_path, params: { results: "accepted" }
    assert_select "#delivery-report article", count: 0
    get @report_path, params: { results: "retried" }
    assert_select "#delivery-report article", count: 0
    LocalSmtp.new(@smtp).run { assert retry_rejected }
    @user.update!(locale: "zh-CN")
    with_dispatch_pause do
      get workspace_broadcast_path(@workspace, @broadcast)
      assert_select "#delivery-summary a", text: "已重试 1 人"
      assert_select "#delivery-summary a[href*='results=accepted']", text: "曾受理 1 人"
      get @report_path
      accepted = css_select("#delivery-report a").find { |item| item.text == "只看曾获受理的收件人" }
      assert accepted
      get accepted["href"]
      assert_select "#delivery-report p", text: "已尝试投递 1 人"
      assert_select "#delivery-report p", text: /SMTP 只报告中继是否受理/
      assert_select "#delivery-report p", text: /每类事件按收件人去重/, count: 0
      assert_select "#delivery-report p", text: /SMTP 曾受理.*受理不能证明送达/
      assert_select "#delivery-report details[open] article", count: 1
      assert_select "#delivery-report .attempt-history", count: 2
      assert_select "#delivery-report .retry-delivery", count: 0
      link = css_select("#delivery-report a").find { |item| item.text == "只看已重试的收件人" }
      assert link
      get link["href"]
      assert_select "#delivery-report article", count: 1
      assert_select "#delivery-report .attempt-history", count: 2
      assert_select "#delivery-report p", text: /SMTP-451/
      assert_select "#delivery-report .retry-delivery", count: 0
      assert_equal 2, @delivery.delivery_attempts.count
      assert_equal "provider_accepted", @delivery.reload.status
      assert_not_requested :post, ENDPOINT
    end
  end

  test "SMTP QUIT disconnect preserves a permanent DATA refusal without offering retry" do
    use_smtp(port: 465)
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :reject, quit: :disconnect).run { 2.times { submit } }
    @attempt = @delivery.reload.delivery_attempt
    assert_equal "failed", @delivery.status
    assert_equal "failed", @attempt.outcome
    assert_nil @attempt.rejection_code
    assert_nil retry_rejected
    assert_equal 1, @delivery.delivery_attempts.count
  end

  test "SMTP QUIT refusal cannot turn an unexpected DATA response into a rejection" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :unexpected, quit: :temporary).run { 2.times { submit } }
    @attempt = @delivery.reload.delivery_attempt
    assert_equal "unknown", @delivery.status
    assert_equal "unknown", @attempt.outcome
    assert_nil @attempt.rejection_code
    assert_nil retry_rejected
    assert_equal 1, @delivery.delivery_attempts.count
  end

  test "SMTP temporary submission refusal permits one explicit retry and a timeout permits none" do
    use_smtp
    prepare_delivery
    LocalSmtp.new(@smtp, reply: :temporary).run { 2.times { submit } }
    @attempt = @delivery.reload.delivery_attempt
    assert_equal "SMTP-451", @attempt.rejection_code
    LocalSmtp.new(@smtp, reply: :drop).run { assert retry_rejected }
    assert_equal "unknown", @delivery.reload.status
    @attempt = @delivery.delivery_attempt
    assert_nil retry_rejected
    submit
    assert_equal 2, @delivery.delivery_attempts.count
  end

  test "competing workers share a single submission" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "msg-race" })
    ready = Concurrent::CountDownLatch.new(2)
    threads = 2.times.map do
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do
          delivery = Delivery.find(@delivery.id)
          ready.count_down
          raise "worker stalled" unless ready.wait(5)
          Broadcasts::SubmitDelivery.call(delivery)
        end
      end
    end
    threads.each(&:value)
    assert_equal "provider_accepted", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
  end

  test "the report links to pre-send opt-outs without counting them as message withdrawals" do
    add_sample(1)
    @approval = schedule_broadcast
    sign_in_for_report
    target = "#{@report_path}?results=suppressed#delivery-report"
    get @report_path
    assert_select "#delivery-report a[href=?]", target, count: 0

    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
    DispatchScheduledBroadcastsJob.perform_now
    assert_equal 1, @approval.delivery_rows.where(status: "suppressed", suppression_reason: "unsubscribed").count
    labels = {
      "en" => [ "Check skipped recipients for earlier opt-outs", /0 unsubscribed through this broadcast/, /Unsubscribed ·/ ],
      "zh-CN" => [ "在已跳过的收件人中查找发送前的退订", /通过本次广播退订 0 人/, /已退订 ·/ ]
    }
    labels.each do |locale, (label, count, reason)|
      @user.update!(locale:)
      [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
        get @report_path, params: { results: "awaiting_submission", after: 999 }, headers: headers
        assert_select "#delivery-report .report-data p", text: count do
          assert_select "a[href=?]", target, text: label
        end
        get @report_path, params: { results: "suppressed" }, headers: headers
        assert_select "#delivery-report a[href=?]", target, count: 0
        assert_select "#delivery-report details[open] article", count: 1
        assert_select "#delivery-report article p", text: reason
        assert_select "#delivery-report .attempt-history, #delivery-report form", count: 0
      end
    end
    assert_empty DeliveryAttempt.all
    assert_not_requested :post, ENDPOINT
  end

  test "first letter keeps a withdrawal separate from a timeout and duplicate late receipts" do
    alder = @identity
    birch = add_sample(1)
    birch.contact.update!(name: "Birch")
    approval = BroadcastApproval.submit!(@broadcast, @user)
    assert_equal :ok, approval.decide!(@user, "approved")
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(alder, topic: "notes")))
    job = Broadcasts::Schedule.new(approval)
    assert_equal :ok, job.register!(@user)
    job.start_if_due!(Time.current)
    stub_request(:post, ENDPOINT).to_timeout
    2.times { submit }
    skipped, waiting = approval.delivery_rows.order(:contact_id)
    assert_equal [ alder.id, "suppressed", "unsubscribed" ], [ skipped.channel_identity_id, skipped.status, skipped.suppression_reason ]
    assert_empty skipped.delivery_attempts
    assert_equal [ birch.id, "unknown" ], [ waiting.channel_identity_id, waiting.status ]
    refute waiting.retryable?
    @identity = birch
    @attempt = waiting.delivery_attempts.sole
    with_certificate do
      post_notification(receipt("Send").deep_merge("mail" => { "destination" => [ alder.address ] }))
      assert_response :unprocessable_content
      assert_empty @attempt.delivery_receipts
      assert_equal "unknown", waiting.reload.status
      2.times do
        post_notification(receipt("Send"), id: "first-letter-accepted")
        assert_response :no_content
      end
      report = Broadcasts::DeliveryReport.new(approval)
      assert_equal({ "suppressed" => 1, "provider_accepted" => 1 }, report.current)
      assert_equal [ 1, 1, 0 ], [ report.attempted, report.accepted, report.receipts.fetch("delivered", 0) ]
      assert_equal 1, @attempt.delivery_receipts.count
      post_notification(receipt("Delivery"))
      assert_response :no_content
    end
    submit
    report = Broadcasts::DeliveryReport.new(approval)
    assert_equal [ 1, 1, 1 ], [ report.attempted, report.accepted, report.receipts.fetch("delivered") ]
    @approval = approval
    sign_in_for_report
    labels = {
      "en" => [ "1 distinct delivery attempted", /once per event.*can overlap.*inbox placement or readership/ ],
      "zh-CN" => [ "已尝试投递 1 人", /每类事件按收件人去重.*请勿相加.*不能证明进了收件箱或有人阅读/ ]
    }
    labels.each do |locale, (count, explanation)|
      @user.update!(locale:)
      [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
        get workspace_broadcast_path(@workspace, @broadcast), headers: headers
        assert_select "#delivery-summary p", text: count, count: 1
        assert_select "#delivery-summary p", text: explanation, count: 1
        get @report_path, params: { results: "unconfirmed" }, headers: headers
        assert_select "#delivery-report p", text: count, count: 1
        assert_select "#delivery-report p", text: explanation, count: 1
        assert_select "#delivery-report article", count: 0
      end
    end
    assert_requested :post, ENDPOINT, times: 1
  end

  test "signed SES notifications reconcile a timeout, reject wrong targets and preserve a late complaint" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_timeout
    submit
    @attempt = @delivery.reload.delivery_attempt
    with_certificate do
      event = receipt("Delivery")
      post_notification(event) { |body| body["Message"] += " " }
      assert_response :forbidden
      post_notification(event) { |body| body["SignatureVersion"] = "1" }
      assert_response :forbidden
      post_notification(event) { |body| body["SigningCertURL"] = "https://other.example.test/cert.pem" }
      assert_response :forbidden
      post_notification(event) { |body| body["TopicArn"] += "-other" }
      assert_response :forbidden
      post_notification(event) { |body| body["Type"] = "SubscriptionConfirmation" }
      assert_response :forbidden
      [ { "sendingAccountId" => "999999999999" }, { "source" => "other@example.test" },
        { "destination" => [ "other@example.test" ] }, { "tags" => { "relaymill_attempt" => [ "unknown" ] } } ].each do |bad_fields|
        post_notification(event.deep_merge("mail" => bad_fields))
        assert_response :unprocessable_content
      end
      assert_empty @attempt.delivery_receipts
      assert_equal "unknown", @delivery.reload.status
      other = Workspace.create!(name: "Different workspace")
      begin
        account = other.configure_ses!(region: @account.region, from_address: @account.from_address,
          access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
        Rails.application.config.x.ses_marketing["channel_#{account.id}".to_sym] = @settings.merge(workspace_id: other.id)
        post_notification(event, account: account)
        assert_response :unprocessable_content
        assert_empty @attempt.delivery_receipts
      ensure
        other.destroy!
      end
      assert_equal "awaiting_confirmation", @broadcast.reload.status
      post_notification(receipt("Send"))
      assert_response :no_content
      assert_equal "provider_accepted", @delivery.reload.status
      2.times { post_notification(event, id: "stable-id"); assert_response :no_content }
      assert_equal "delivered", @delivery.reload.status
      assert_equal "msg-1", @attempt.reload.provider_message_id
      assert_equal 2, @attempt.delivery_receipts.count
      post_notification(receipt("Complaint").deep_merge("mail" => { "messageId" => "msg-2" }))
      assert_response :unprocessable_content
      assert_empty AddressSuppression.for_identity(@identity)
      post_notification(receipt("Complaint"))
      assert_response :no_content
      post_notification(event)
      assert_response :no_content
      assert_equal "complained", @delivery.reload.status
      assert_equal "complaint", AddressSuppression.for_identity(@identity).sole.reason
      submit
      assert_requested :post, ENDPOINT, times: 1
      assert_not_requested :get, /.*/
    end
  end

  test "SNS certificate rotation preserves the original attempt and late complaint across the overlap" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_timeout
    submit
    @attempt = @delivery.reload.delivery_attempt
    assert_equal "unknown", @delivery.status

    with_certificate(count: 2) do |previous, current|
      # Both signers remain trusted by the fixture throughout. Only the
      # regional certificates provisioned for this account change.
      certificates = @settings.fetch(:signing_certificates)
      certificates.delete(current.url)
      post_notification(receipt("Send"), signer: previous)
      assert_response :no_content
      assert_equal "provider_accepted", @delivery.reload.status

      certificates[current.url] = current.pem
      [ current, previous ].each do |signer|
        post_notification(receipt("Delivery"), id: "overlap", signer: signer)
        assert_response :no_content
      end
      assert_equal 1, @attempt.delivery_receipts.where(notification_id: "overlap").count
      assert_equal "delivered", @delivery.reload.status

      certificates.delete(previous.url)
      post_notification(receipt("Complaint"), id: "late", signer: previous)
      assert_response :forbidden
      assert_equal 2, @attempt.delivery_receipts.count
      assert_empty AddressSuppression.for_identity(@identity)
      post_notification(receipt("Complaint"), id: "late", signer: current)
      assert_response :no_content
      post_notification(receipt("Delivery"), signer: current)
      assert_response :no_content
    end

    submit
    assert_equal "complained", @delivery.reload.status
    assert_equal "complaint", AddressSuppression.for_identity(@identity).sole.reason
    assert_equal @attempt.id, @delivery.delivery_attempts.sole.id
    assert_equal "msg-1", @attempt.reload.provider_message_id
    assert_equal 4, @attempt.delivery_receipts.count
    assert_requested :post, ENDPOINT, times: 1
    assert_not_requested :get, /.*/
  end

  test "hard bounce applies to the original address even after an edit" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "msg-1" })
    submit
    @attempt = @delivery.reload.delivery_attempt
    with_certificate do
      event = receipt("Bounce")
      event["mail"].delete("tags")
      post_notification(event.deep_merge("bounce" => { "bounceType" => "Transient" }))
      assert_response :unprocessable_content
      assert_empty AddressSuppression.for_identity(@identity)
      @identity.update!(address: "replacement@example.test")
      2.times { post_notification(event, id: "bounce-1"); assert_response :no_content }
      assert_equal "bounced", @delivery.reload.status
      assert_empty AddressSuppression.for_identity(@identity)
      entry = AddressSuppression.find_by!(workspace_id: @workspace.id, address_digest: @attempt.address_digest)
      assert_equal "hard_bounce", entry.reason
      assert_equal 1, @attempt.delivery_receipts.count
      sign_in_for_report
      get @report_path
      assert_select "#delivery-report p", text: "1 accepted by SES · 0 delivered · 0 failed"
      assert_select "#delivery-report p", text: "1 hard bounce · 0 complaints"
      assert_select "#delivery-report article", text: /Hard bounce/
      refute_includes response.body, @identity.address
    end
  end

  test "a receipt racing the SDK response takes precedence" do
    prepare_delivery
    with_certificate do
      stub_request(:post, ENDPOINT).to_return do
        @attempt = @delivery.reload.delivery_attempt
        post_notification(receipt("Delivery"))
        assert_response :no_content
        { body: { MessageId: "msg-1" }.to_json }
      end
      submit
      assert_equal "delivered", @delivery.reload.status
      assert_equal "provider_accepted", @attempt.reload.outcome
    end
  end

  test "approval results preserve each confirmed step despite later complaints and duplicate delivery events" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_timeout
    submit
    @attempt = @delivery.reload.delivery_attempt
    sign_in_for_report
    get @report_path
    assert_response :success
    assert_select "p", text: /1 awaiting confirmation/
    with_certificate do
      %w[Delivery Complaint Delivery Send].each do |event|
        post_notification(receipt(event))
        assert_response :no_content
      end
    end
    get @report_path
    assert_response :success
    assert_select "p", text: "1 accepted by SES · 1 delivered · 0 failed"
    assert_select "p", text: "0 hard bounces · 1 complaint"
    assert_select "p", text: /awaiting confirmation/, count: 0
    assert_select "#delivery-report article h3", text: "Contact ##{@identity.contact_id} · Complaint"
    assert_select "#delivery-report article p", text: /Local result · Inconclusive/, count: 1
    assert_select "#delivery-report article p", text: /SES notification · Delivered/, count: 1
    assert_select "#delivery-report article p", text: /SES notification · Complaint/, count: 1
    assert_select "#delivery-report article time", count: 5
    [ @identity.address, @attempt.reference, @attempt.address_digest, @attempt.topic_arn,
      @attempt.reload.provider_message_id, *@attempt.delivery_receipts.pluck(:notification_id) ].each do |value|
      refute_includes response.body, value
    end
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select ".delivery-summary dl dd", count: 7
    assert_equal %w[1 1 0 1 0 0 0], css_select(".delivery-summary dd").map(&:text)
    assert_select ".delivery-summary [role=status]", count: 0
    assert_select ".delivery-summary a", text: "View delivery report", count: 1
    assert_requested :post, ENDPOINT, times: 1
  end

  test "SES receipt filters keep earlier delivery visible after complaint and isolate hard bounces" do
    reader = @identity
    bounced = add_sample(1)
    add_sample(2)
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    with_certificate do
      { reader => %w[Delivery Complaint Delivery], bounced => %w[Bounce Bounce] }.each do |identity, events|
        @identity = identity
        delivery = @broadcast.deliveries.find_by!(contact_id: identity.contact_id)
        @attempt, = Broadcasts::SubmitDelivery.new(delivery).claim
        events.each do |event|
          message = receipt(event)
          message["mail"]["messageId"] = "receipt-#{identity.id}"
          post_notification(message)
          assert_response :no_content
        end
      end
    end
    @workspace.memberships.sole.update!(role: "viewer", approver: false)
    sign_in_for_report
    get workspace_broadcast_path(@workspace, @broadcast)
    links = css_select(".delivery-summary a").to_h { |link| [ link.text, link["href"] ] }
    { "1 delivered" => [ reader, "Delivered" ], "1 with complaints" => [ reader, "Complaint" ],
      "1 with hard bounces" => [ bounced, "Hard bounce" ] }.each do |label, (identity, event)|
      get links.fetch(label)
      current = identity == reader ? "Complaint" : "Hard bounce"
      assert_select "#delivery-report details[open] article", count: 1
      assert_select "#delivery-report article h3", text: "Contact ##{identity.contact_id} · #{current}"
      assert_select "#delivery-report article p", text: /SES notification · #{event}/, count: 1
      assert_select "#delivery-report article button", count: 0
      refresh = css_select("#delivery-report .report-refresh a").sole["href"]
      assert_equal links.fetch(label).delete_suffix("#delivery-report"), refresh
      get refresh, headers: { "X-RelayMill-Report" => "refresh" }
      assert_select "#delivery-report article", count: 1
      refute_match(/@example|receipt-\d|arn:aws/, response.body)
    end
    @user.update!(locale: "zh-CN")
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select "html[lang=zh-CN] .delivery-summary h2", text: "投递概览"
    assert_select "#delivery-summary dt", text: "SES 已受理"
    assert_select "#delivery-summary a", text: "已送达 1 人"
    get links.fetch("1 delivered")
    assert_select "html[lang=zh-CN] #delivery-report h2", text: "投递结果"
    assert_select "#delivery-report article h3", text: "联系人 ##{reader.contact_id} · 投诉"
    assert_select "#delivery-report article p", text: /SES 通知 · 已送达/, count: 1
    assert_select "#delivery-report article p", text: /SES 通知 · 投诉/, count: 1
    assert_select "#delivery-report .report-refresh a", text: "刷新报告"
    get css_select("#delivery-report .report-refresh a").sole["href"], headers: { "X-RelayMill-Report" => "refresh" }
    assert_select "#delivery-report[lang=zh-CN] .report-message[data-updated=?]", "报告已更新。"
    assert_select "#delivery-report a", text: "只看硬退信"
    assert_select "#delivery-report form", count: 0
    assert_no_match(/translation missing|translation_missing|Recipient results|Show only|SES notification/i, response.body)
    get workspace_broadcast_approval_path(@workspace.id + 1, @broadcast, @approval), params: { results: "delivered" }
    assert_response :not_found
    assert_not_requested :post, ENDPOINT
  end

  test "the broadcast flags only the latest inactive schedule and links to the original decision" do
    @approval = schedule_broadcast
    sign_in_for_report
    path = workspace_broadcast_path(@workspace, @broadcast)
    @identity.contact.update!(name: "Revised")
    DispatchScheduledBroadcastsJob.perform_now
    assert_equal "superseded", @approval.reload.status
    get path
    assert_select "#inactive-schedule[role=alert]", text: /The previous schedule will not run/
    assert_select "#inactive-schedule a[href=?]", "#{@report_path}#delivery-report"
    assert_select "#broadcast-status", text: /Draft/

    replacement = schedule_broadcast
    get path
    assert_select "#inactive-schedule", count: 0
    assert_select "#broadcast-status", text: /Scheduled/
    assert_equal :ok, replacement.revoke!(@user)
    @user.update!(locale: "zh-CN")
    get path
    assert_select "#inactive-schedule", text: /批准已撤回，原排期不会执行/
    assert_empty @broadcast.deliveries
    assert_not_requested :post, ENDPOINT
  end

  test "a revoked broadcast distinguishes pending claims and partial submission on both reports" do
    add_sample(1)
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "accepted" })
    Broadcasts::SubmitDelivery.call(@broadcast.deliveries.order(:id).first)
    assert_equal :ok, @approval.revoke!(@user)
    assert_equal "stopped", @broadcast.reload.status
    submit
    assert_equal "partially_submitted", @broadcast.reload.status
    sign_in_for_report
    path = workspace_broadcast_path(@workspace, @broadcast)
    { "en" => [ /Partially submitted/, /Approval revoked.*avoid resending/ ],
      "zh-CN" => [ /部分已提交，部分已跳过/, /批准已撤回.*切勿整批重发/ ] }.each do |locale, (state, warning)|
      @user.update!(locale:)
      [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
        get path, headers: headers
        assert_select "#broadcast-status", text: state
        assert_select '#delivery-summary[data-approval-status="revoked"] [role=alert]', text: warning
        assert_select '#delivery-summary a[href*="results=suppressed"]', count: 1
        get @report_path, headers: headers
        assert_select "#delivery-report .report-data p", text: state
        assert_select "#delivery-report [role=alert]", text: warning
        assert_select "#delivery-report form", count: 0
      end
    end
    assert_requested :post, ENDPOINT, times: 1
  end

  test "a suppression outside the newer approval does not make its summary partial" do
    withdrawn = add_sample(1)
    previous = BroadcastApproval.submit!(@broadcast, @user)
    assert_equal :ok, previous.decide!(@user, "approved")
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(withdrawn, topic: "notes")))
    assert_equal :ok, Broadcasts::Schedule.new(previous).register!(@user)
    assert_equal "suppressed", previous.delivery_rows.sole.status
    assert_equal :ok, previous.revoke!(@user)
    @broadcast.broadcast_recipients.find_by!(contact_id: withdrawn.contact_id).destroy!
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "accepted" })
    submit
    assert_equal "sent", @broadcast.reload.status
    assert_equal "provider_accepted", @approval.delivery_rows.sole.status
    sign_in_for_report
    get workspace_broadcast_path(@workspace, @broadcast)
    assert_select "#broadcast-status", text: /Submission complete/
    assert_select "#inactive-schedule, #delivery-summary [role=alert]", count: 0
    assert_requested :post, ENDPOINT, times: 1
  end

  test "broadcast summary links a viewer to the started approval and distinguishes skips from unknowns" do
    withdrawn = add_sample(1)
    @approval = schedule_broadcast
    sign_in_for_report
    path = workspace_broadcast_path(@workspace, @broadcast)
    get path
    assert_select ".delivery-summary", count: 0
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(withdrawn, topic: "notes")))
    DispatchScheduledBroadcastsJob.perform_now
    @workspace.memberships.find_by!(user: @user).update!(role: "viewer", approver: false)
    get path
    pending = css_select(".delivery-summary a").find { |link| link.text == "1 awaiting submission" }
    assert pending, "Missing pending submission link"
    get pending["href"]
    assert_select "#delivery-report details[open] article", count: 1
    assert_select "#delivery-report h3", text: /Claimed locally/
    assert_select "#delivery-report form, #delivery-report .attempt-history", count: 0
    get path
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select 'meta[name="turbo-cache-control"][content="no-cache"]'
    refresh = css_select(".delivery-summary .report-refresh a").sole["href"]
    assert_equal path, refresh
    assert_nil Broadcasts::DeliveryReport.new(@approval, details: false).rows
    stub_request(:post, ENDPOINT).to_timeout
    submit
    get refresh, headers: { "X-RelayMill-Report" => "refresh" }
    assert_response :success
    assert_select "#broadcast-status", text: /Awaiting confirmation/
    assert_select ".recipient-review, form, main", count: 0
    assert_select ".delivery-summary [role=status]", text: /Submission uncertain/
    assert_select ".delivery-summary p", text: "2 contacts in the approved audience"
    assert_select ".delivery-summary button", count: 0
    refute_match(/@example|msg-1|arn:aws/, css_select(".delivery-summary").sole.text)
    links = css_select(".delivery-summary a").to_h { |link| [ link.text, link["href"] ] }
    { "1 unconfirmed" => "Awaiting confirmation", "1 suppressed" => "Suppressed" }.each do |label, result|
      url = links.fetch(label)
      assert_equal @report_path, URI.parse(url).path
      get url
      assert_select "#delivery-report article", count: 1
      assert_select "#delivery-report details[open] h3", text: /#{result}/
    end
    get workspace_broadcast_path(@workspace.id + 1, @broadcast)
    assert_response :not_found
    get workspace_broadcast_path(@workspace.id + 1, @broadcast), headers: { "X-RelayMill-Report" => "refresh" }
    assert_response :not_found
    assert_requested :post, ENDPOINT, times: 1
  end

  test "retry history counts each delivery once across pages even after another rejection" do
    size = Broadcasts::DeliveryReport::PAGE_SIZE
    (size + 1).times { |index| add_sample(index) }
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    deliveries = @broadcast.deliveries.order(:id).to_a
    stub_request(:post, ENDPOINT).to_return_json(status: 400, headers: { "x-amzn-errortype" => "MessageRejected" },
      body: { message: "synthetic" })
    deliveries.each_with_index do |delivery, index|
      attempt, = Broadcasts::SubmitDelivery.new(delivery).claim
      attempt.record_response!("failed", nil, rejection_code: "MessageRejected")
      next if index > size
      (index.zero? ? 2 : 1).times do
        attempt = Broadcasts::SubmitDelivery.retry_failed(delivery, attempt_id: attempt.id, user: @user)
        assert_equal "failed", attempt.outcome
      end
    end
    @workspace.memberships.sole.update!(role: "viewer", approver: false)
    sign_in_for_report
    get workspace_broadcast_path(@workspace, @broadcast)
    link = css_select("#delivery-summary a").find { |item| item.text == "#{size + 1} with retries" }
    assert link
    get link["href"]
    assert_select "#delivery-report article", count: size
    assert_select "#delivery-report p", text: "#{size + 2} distinct deliveries attempted"
    assert_select "#delivery-report article:first-of-type .attempt-history", count: 3
    links = css_select("#delivery-report article:first-of-type .attempt-history a").map { |link| link["href"] }
    ids = deliveries.first.delivery_attempts.order(:id).pluck(:id)
    assert_equal ids.map { |id| "#{@report_path}?attempt=#{id}#delivery-report" }.sort, links.sort
    assert_select "#delivery-report .retry-delivery", count: 0
    assert_select "#delivery-report a", text: "Show only failed"
    more = css_select("#delivery-report a").find { |item| item.text == "More results" }
    get more["href"]
    assert_equal more["href"].delete_suffix("#delivery-report"), css_select("#delivery-report .report-refresh a").sole["href"]
    assert_select "#delivery-report details[open] article", count: 1
    assert_select "#delivery-report p", text: "#{size + 2} distinct deliveries attempted"
    assert_select "#delivery-report article h3", text: /Contact ##{deliveries.fetch(size).contact_id} ·/
    assert_select "#delivery-report a", text: "More results", count: 0
    assert_requested :post, ENDPOINT, times: size + 2
  end

  test "acceptance follows the same recipients as the total across pages and excludes unknown submissions" do
    size = Broadcasts::DeliveryReport::PAGE_SIZE
    (size + 1).times { |index| add_sample(index) }
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    deliveries = @broadcast.deliveries.order(:id).to_a
    deliveries.each_with_index do |delivery, index|
      attempt, = Broadcasts::SubmitDelivery.new(delivery).claim
      attempt.record_response!("provider_accepted", "example-#{index}") unless index.zero?
    end

    sign_in_for_report
    assert_no_difference [ "DeliveryAttempt.count", "DeliveryReceipt.count", "SolidQueue::Job.count" ] do
      get workspace_broadcast_path(@workspace, @broadcast)
      link = css_select("#delivery-summary a").find { |item| item.text == "#{size + 1} accepted at least once" }
      assert link
      get link["href"]
      assert_response :success
      assert_select "#delivery-report article", count: size
      assert_select "#delivery-report article h3", text: /Contact ##{deliveries.first.contact_id} ·/, count: 0
      assert_select "#delivery-report p", text: /#{size + 1} accepted by SES/
      assert_select "#delivery-report p", text: /Acceptance does not confirm delivery/
      more = css_select("#delivery-report a").find { |item| item.text == "More results" }
      assert_includes more["href"], "results=accepted"
      get more["href"]
      assert_select "#delivery-report details[open] article", count: 1
      assert_select "#delivery-report article h3", text: /Contact ##{deliveries.last.contact_id} ·/
      assert_select ".attempt-history a[href=?]", "#{@report_path}?attempt=#{deliveries.last.delivery_attempt.id}#delivery-report", count: 1
      assert_equal more["href"].delete_suffix("#delivery-report"), css_select("#delivery-report .report-refresh a").sole["href"]
      first = css_select("#delivery-report a").find { |item| item.text == "First page of filtered results" }
      assert_equal link["href"], first["href"]

      # The old filter can still show someone else after the target has left it.
      get @report_path, params: { results: "unconfirmed" }, headers: { "X-RelayMill-Report" => "refresh" }
      assert_select "#delivery-report article h3", text: /Contact ##{deliveries.first.contact_id} ·/
      assert_select "#delivery-report a[href='#report-attempt']", text: "Find by attempt number"
      number = deliveries.last.delivery_attempt.id
      path = "#{@report_path}?attempt=#{number}"
      [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
        get path, headers: headers
        assert_response :success
        assert_select "#delivery-report .report-refresh a[href=?]", path
        assert_select "#delivery-report details[open] article", count: 1
        assert_select ".attempt-history mark", text: "Attempt ##{number}"
        assert_select "#delivery-report article h3", text: /Contact ##{deliveries.last.contact_id} · Accepted by SES/
        assert_select "#delivery-report p", text: /#{size + 1} accepted by SES/
        assert_select "#delivery-report p", text: /1 awaiting confirmation/
        assert_select "#delivery-report a", text: "More results", count: 0
        assert_select "#delivery-report a[href=?]", "#{@report_path}#delivery-report", text: "All results"
      end
    end
    assert_not_requested :post, ENDPOINT
  end

  test "delivery receipt pagination keeps its filter and counts each recipient once" do
    size = Broadcasts::DeliveryReport::PAGE_SIZE
    (size + 1).times { |index| add_sample(index) }
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    deliveries = @broadcast.deliveries.order(:id).to_a
    deliveries.first(size + 1).each do |delivery|
      attempt, = Broadcasts::SubmitDelivery.new(delivery).claim
      2.times do
        attempt.delivery_receipts.create!(event: "delivered", notification_id: SecureRandom.uuid, received_at: Time.current)
      end
    end
    sign_in_for_report
    get @report_path
    link = css_select("#delivery-report a").find { |item| item.text == "Show only recipients with a delivery receipt" }
    get link["href"]
    assert_select "#delivery-report article", count: size
    assert_select "#delivery-report p", text: /#{size + 1} delivered/
    more = css_select("#delivery-report a").find { |item| item.text == "More results" }
    get more["href"]
    assert_equal more["href"].delete_suffix("#delivery-report"), css_select("#delivery-report .report-refresh a").sole["href"]
    assert_select "#delivery-report details[open] article", count: 1
    assert_select "#delivery-report article h3", text: /Contact ##{deliveries.fetch(size).contact_id} ·/
    assert_select "#delivery-report article p", text: /SES notification · Delivered/, count: 1
    assert_select "#delivery-report a", text: "More results", count: 0
    first = css_select("#delivery-report a").find { |item| item.text == "First page of filtered results" }
    assert first
    assert_equal link["href"], first["href"]
    get first["href"]
    assert_response :success
    assert_select "#delivery-report details[open] article", count: size
    assert_select "#delivery-report a", text: "First page of filtered results", count: 0
    assert_select "#delivery-report a", text: "More results", count: 1
    assert_not_requested :post, ENDPOINT
  end

  test "restored reports keep the source boundary on full and refreshed results" do
    previous = ENV.delete("RELAYMILL_RESTORE_REVIEW")
    review = Rails.application.config.x.restore_review
    checkpoint = review.checkpoint_at
    prepare_delivery
    @attempt, = Broadcasts::SubmitDelivery.new(@delivery).claim
    sign_in_for_report
    summary = workspace_broadcast_path(@workspace, @broadcast)
    with_dispatch_pause do
      [ summary, @report_path ].each do |path|
        get path
        assert_select ".report-data", count: 1
        assert_select ".report-copy", count: 0
      end
    end

    labels = {
      "en" => [ "Request ##{@approval.id}", "Refresh reads only this copy", "Snapshot only", "Source checkpoint" ],
      "zh-CN" => [ "审批单 ##{@approval.id}", "刷新只读取这份副本", "仅含快照", "原机检查点" ]
    }
    with_certificate do
      [ nil, "Send", "Delivery" ].each do |event|
        if event
          post_notification(receipt(event))
          assert_response :no_content
        end
        ENV["RELAYMILL_RESTORE_REVIEW"] = "1"
        review.checkpoint_at = event && Time.iso8601("2026-12-16T14:30:12.345678+08:00")
        filter = event == "Delivery" ? "awaiting_feedback" : "unconfirmed"
        labels.each do |locale, (request, scope, base, replayed)|
          @user.update!(locale:)
          [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
            [ summary, @report_path ].each do |path|
              get path, params: path == summary ? {} : { results: filter }, headers: headers
              assert_response :success
              assert_select ".report-data > .report-copy", count: 1
              note = css_select(".report-data > .report-copy").sole
              [ request, scope, event ? replayed : base ].each { |term| assert_includes note.text, term }
              assert_select '.report-copy time[datetime="2026-12-16T06:30:12.345678Z"]', count: event ? 1 : 0
              assert_select ".report-refresh time", count: 1
              assert_select ".report-data .retry-delivery", count: 0
              next if path == summary

              assert_select "#delivery-report article", count: event ? 0 : 1
              assert_select "#delivery-report p", text: /has not reported|尚未报告/, count: 0
              assert_select "#delivery-report p", text: /Do not resend based on a missing report|请勿因此重发/,
                count: event == "Send" ? 1 : 0
              assert_select "#delivery-report [role=status]", text: /will not retry|不会重发/, count: event ? 0 : 1
            end
            get @report_path, params: { attempt: @attempt.id }, headers: headers
            assert_response :success
            assert_select "#delivery-report .report-copy", text: /#{Regexp.escape(scope)}/
            assert_select ".attempt-history mark", text: /##{@attempt.id}\z/
            assert_select "#delivery-report article", count: 1
            assert_select ".retry-delivery", count: 0
          end
        end
        ENV.delete("RELAYMILL_RESTORE_REVIEW")
      end
    end
    assert_equal [ @attempt.id ], @delivery.reload.delivery_attempts.pluck(:id)
    assert_not_requested :post, ENDPOINT
  ensure
    review.checkpoint_at = checkpoint
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "empty receipt filters point back to the original attempt in both languages" do
    prepare_delivery
    @attempt, = Broadcasts::SubmitDelivery.new(@delivery).claim
    sign_in_for_report
    note = "#delivery-report .delivery-rows > p.field-help"
    labels = {
      "en" => [ "Request ##{@approval.id}", "Show recipients accepted at least once", "All results",
        "Recipient results", "original attempt number", "neither acceptance nor delivery", "Do not resend" ],
      "zh-CN" => [ "审批单 ##{@approval.id}", "只看曾获受理的收件人", "全部结果",
        "收件人结果", "原尝试编号", "不能证明已受理或送达", "请勿据此重发" ]
    }
    with_certificate do
      { "Send" => "unconfirmed", "Delivery" => "awaiting_feedback" }.each do |event, filter|
        get @report_path, params: { results: filter }
        assert_select "#delivery-report article", count: 1
        assert_select note, count: 0
        post_notification(receipt(event))
        assert_response :no_content
        labels.each do |locale, terms|
          @user.update!(locale:)
          [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
            get @report_path, params: { results: filter }, headers: headers
            assert_response :success
            assert_select "#delivery-report article, #delivery-report form", count: 0
            assert_select "#delivery-report a[href=?]", "#{@report_path}?results=accepted#delivery-report", text: terms[1], count: 1
            assert_select "#delivery-report a[href=?]", "#{@report_path}#delivery-report", text: terms[2], count: 1
            assert_select note, count: 1
            message = css_select(note).sole.text
            terms.each { |term| assert_includes message, term }
            assert_select "#{note} > strong:first-child", text: /#{terms.last}/, count: 1
          end
        end
      end
    end
    assert_equal [ @attempt.id ], @delivery.reload.delivery_attempts.pluck(:id)
    assert_not_requested :post, ENDPOINT
  end

  test "empty receipt filters respect the page cursor and omit unavailable SMTP options" do
    use_smtp
    prepare_delivery
    sign_in_for_report
    note = "#delivery-report .delivery-rows > p.field-help"
    get @report_path, params: { results: "unconfirmed" }
    assert_select note, count: 0
    attempt, = Broadcasts::SubmitDelivery.new(@delivery).claim
    get @report_path, params: { results: "unconfirmed", after: @delivery.id }
    assert_select note, text: /First page of filtered results/
    assert_select "#delivery-report a[href=?]", "#{@report_path}?results=unconfirmed#delivery-report", text: "First page of filtered results"
    attempt.record_response!("failed", nil)
    get @report_path, params: { results: "unconfirmed" }
    assert_select note, text: /All results/
    assert_select note, text: /First page|accepted at least once|delivery receipt/, count: 0
    assert_select "#delivery-report a", text: /accepted at least once|delivery receipt/, count: 0
    get @report_path, params: { results: "awaiting_feedback", after: @delivery.id }
    assert_select note, count: 0
    assert_equal [ attempt.id ], @delivery.reload.delivery_attempts.pluck(:id)
    assert_not_requested :post, ENDPOINT
  end

  test "acceptance awaiting feedback is separate from unknown submissions and clears after a late receipt" do
    other = add_sample(1)
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    @delivery = @broadcast.deliveries.find_by!(contact_id: @identity.contact_id)
    @attempt, = Broadcasts::SubmitDelivery.new(@delivery).claim
    unknown = @broadcast.deliveries.find_by!(contact_id: other.contact_id)
    assert Broadcasts::SubmitDelivery.new(unknown).claim
    sign_in_for_report
    with_certificate do
      get @report_path, params: { results: "unconfirmed" }
      assert_select "#delivery-report article", count: 2
      assert_select ".attempt-history p", text: /Attempt ##{@attempt.id} ·/
      href = "#{@report_path}?attempt=#{@attempt.id}#delivery-report"
      assert_select ".attempt-history a[href=?][data-turbo-prefetch=false]", href, text: "Attempt ##{@attempt.id}", count: 1
      link = css_select(".attempt-history a").find { |item| item["href"] == href }
      post_notification(receipt("Send"))
      assert_response :no_content
      get @report_path, params: { results: "unconfirmed" }, headers: { "X-RelayMill-Report" => "refresh" }
      assert_select "#delivery-report article", count: 1
      assert_select "#delivery-report article h3", text: /Contact ##{other.contact_id} ·/
      assert_select "#delivery-report a[href='#report-attempt']", count: 1
      assert_select ".attempt-history a[href=?]", href, count: 0
      get link["href"]
      assert_select "#delivery-report article", count: 1
      assert_select ".attempt-history a, #delivery-report form", count: 0
      assert_select ".attempt-history mark", text: "Attempt ##{@attempt.id}"
      assert_select "#delivery-report article h3", text: "Contact ##{@identity.contact_id} · Accepted by SES"
      get @report_path
      assert_select "#delivery-report p", text: /1 awaiting confirmation/
      assert_select "#delivery-report p", text: /1 accepted without delivery feedback/
      filter = css_select("#delivery-report a").find { |link| link.text == "Show only accepted without feedback" }
      assert filter
      get filter["href"]
      assert_select "#delivery-report details[open] article", count: 1
      assert_select "#delivery-report article h3", text: "Contact ##{@identity.contact_id} · Accepted by SES"
      assert_select "#delivery-report article button", count: 0
      refresh = css_select("#delivery-report .report-refresh a").sole["href"]
      assert_equal filter["href"].delete_suffix("#delivery-report"), refresh
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select 'meta[name="turbo-cache-control"][content="no-cache"]'
      assert_select "#delivery-report .report-refresh time[datetime]", text: /UTC/
      post_notification(receipt("Delivery"))
      assert_response :no_content
      get refresh, headers: { "X-RelayMill-Report" => "refresh" }
      assert_select ".approval-message, form, main, code", count: 0
      assert_select "#delivery-report article", count: 0
      assert_select "#delivery-report p", text: "No matching results on this page."
      assert_select "#delivery-report p", text: "1 accepted by SES · 1 delivered · 0 failed"
      assert_select "#delivery-report p", text: /accepted without delivery feedback/, count: 0
      get @report_path, params: { attempt: @attempt.id }, headers: { "X-RelayMill-Report" => "refresh" }
      assert_select ".attempt-history mark", text: "Attempt ##{@attempt.id}"
      assert_select "#delivery-report article h3", text: "Contact ##{@identity.contact_id} · Delivered"
      assert_select "#delivery-report p", text: /1 awaiting confirmation/
      assert_select "#delivery-report form", count: 0
      get @report_path, params: { results: "invalid" }
      assert_select "#delivery-report article", count: 2
    end
    assert_not_requested :post, ENDPOINT
  end

  test "two processes sharing a backlog keep an interrupted attempt unknown across pause and resume" do
    51.times { |index| add_sample(index) }
    schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    rows = @broadcast.deliveries.order(:id).to_a
    assert_equal 52, rows.size
    first, second = rows
    withdrawn = ChannelIdentity.find(rows.fetch(50).channel_identity_id)

    # The parent cannot invalidate its SQL cache when either child commits.
    pending = -> { Delivery.uncached { @broadcast.deliveries.ready_for_submission.count } }
    SubmissionWorker.open(@account, @settings) do |one|
      SubmissionWorker.open(@account, @settings) do |two|
        one.wait_for("page")
        two.wait_for("page")
        one.release(:claim)
        one.wait_for("attempt #{first.id}")
        assert_equal 51, pending.call
        two.release(:claim)
        two.wait_for("attempt #{second.id}")
        assert_equal 50, pending.call
        [ first, second ].each do |row|
          assert_equal "unknown", row.reload.status
          assert_nil row.delivery_attempts.sole.responded_at
        end
        one.finish(:interrupt)
        two.finish(:accept_and_pause)
      end
    end

    assert_equal "provider_accepted", second.reload.status
    with_dispatch_pause do
      submit
      assert_equal 50, pending.call
      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(withdrawn, topic: "notes")))
    end
    stub_request(:post, ENDPOINT).to_return do
      { body: { MessageId: SecureRandom.uuid }.to_json }
    end
    2.times { submit }
    assert_equal "unknown", first.reload.status
    assert_nil first.delivery_attempts.sole.responded_at
    assert_equal "unsubscribed", rows.fetch(50).reload.suppression_reason
    assert_equal 50, @broadcast.deliveries.where(status: "provider_accepted").count
    attempts = DeliveryAttempt.where(delivery_id: rows.map(&:id))
    assert_equal 51, attempts.count
    assert_equal 51, attempts.distinct.count(:delivery_id)
    assert_empty @broadcast.deliveries.ready_for_submission
    assert_requested :post, ENDPOINT, times: 49
  end

  test "one submission scan finishes its original pages while another writer queues more broadcasts" do
    @broadcast.update!(email_format: "plain_text", subject: "Original", body_markdown: "First batch")
    50.times { |index| add_sample(index) }
    schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    assert_equal 51, @broadcast.deliveries.ready_for_submission.count

    later, withdrawn = 2.times.map do |index|
      identity = add_sample(100 + index, select_recipient: false)
      draft = @broadcast.dup
      draft.update!(name: "Later #{index}", subject: "Later #{index}")
      draft.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id)
      schedule_broadcast(draft)
      draft
    end
    submissions = 0
    stub_request(:post, ENDPOINT).to_return do
      submissions += 1
      if submissions == 1
        Thread.new do
          Delivery.connection_pool.with_connection { DispatchScheduledBroadcastsJob.perform_now }
        end.value
      end
      { body: { MessageId: SecureRandom.uuid }.to_json }
    end

    submit
    assert_equal 51, @broadcast.deliveries.where(status: "provider_accepted").count
    assert_equal 51, submissions
    queued = [ later, withdrawn ].map { |draft| draft.deliveries.ready_for_submission.sole }
    assert_empty DeliveryAttempt.where(delivery_id: queued.map(&:id))
    with_dispatch_pause { submit }
    assert_equal 51, submissions
    identity = ChannelIdentity.find(queued.last.channel_identity_id)
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(identity, topic: "notes")))
    2.times { submit }
    assert_equal "provider_accepted", queued.first.reload.status
    assert_equal 1, queued.first.delivery_attempts.count
    assert_equal "suppressed", queued.last.reload.status
    assert_empty queued.last.delivery_attempts
    assert_empty Delivery.ready_for_submission.where(id: queued.map(&:id))
    assert_equal 52, submissions
    assert_requested :post, ENDPOINT, times: 52
  end

  test "a pause during submission stops the backlog scan and leaves uncertainty alone on resume" do
    51.times { |index| add_sample(index) }
    schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    deliveries = @broadcast.deliveries.order(:id).to_a
    assert_equal 52, deliveries.size
    withdrawn = ChannelIdentity.find(deliveries.fetch(50).channel_identity_id)
    addresses = []
    stub_request(:post, ENDPOINT).to_return do |request|
      addresses << JSON.parse(request.body).dig("Destination", "ToAddresses").sole
      if addresses.one?
        ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
        { status: 503 }
      else
        { body: { MessageId: "msg-#{addresses.size}" }.to_json }
      end
    end

    scans = 0
    watch = lambda do |*, event|
      sql = event[:sql]
      scans += 1 if event[:name] == "Delivery Load" && sql.include?('"deliveries"."status"') && sql.include?("LIMIT")
    end
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    begin
      ActiveSupport::Notifications.subscribed(watch, "sql.active_record") { 2.times { submit } }
      assert_equal 1, scans
      assert_equal 1, addresses.size
      assert_equal "unknown", deliveries.first.reload.status
      assert_equal 51, @broadcast.deliveries.ready_for_submission.count
      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(withdrawn, topic: "notes")))
    ensure
      ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
    end

    2.times { submit }
    assert_equal "unknown", deliveries.first.reload.status
    assert_equal 1, deliveries.first.delivery_attempts.count
    assert_equal "unsubscribed", deliveries.fetch(50).reload.suppression_reason
    refute_includes addresses, withdrawn.address
    assert_equal 50, @broadcast.deliveries.where(status: "provider_accepted").count
    assert_equal 51, addresses.uniq.size
    assert_requested :post, ENDPOINT, times: 51
    assert_empty @broadcast.deliveries.ready_for_submission
  end

  test "a second submission batch respects a late withdrawal and revocation without polling every permission per claim" do
    52.times { |index| add_sample(index) }
    approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    deliveries = @broadcast.deliveries.order(:id).to_a
    assert_equal 53, deliveries.size
    withdrawn = ChannelIdentity.find(deliveries.fetch(50).channel_identity_id)
    submitted = []
    stub_request(:post, ENDPOINT).to_return do |request|
      submitted << JSON.parse(request.body).dig("Destination", "ToAddresses").sole
      case submitted.size
      when 50
        TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(withdrawn, topic: "notes")))
        withdrawn.contact.update!(name: nil)
      when 51
        assert_equal :ok, approval.revoke!(@user)
      end
      { body: { MessageId: "msg-#{submitted.size}" }.to_json }
    end
    permission_reads = 0
    handoff_grant_joins = 0
    selects = 0
    count = lambda do |*, payload|
      sql = payload[:sql]
      next if payload[:cached] || !sql.start_with?("SELECT")
      selects += 1
      permission_reads += 1 if sql.include?('FROM "marketing_permissions"')
      handoff_grant_joins += 1 if sql.include?('JOIN "marketing_permissions"')
    end
    ActiveSupport::Notifications.subscribed(count, "sql.active_record") { 2.times { submit } }
    assert_equal 51, submitted.uniq.size
    assert_requested :post, ENDPOINT, times: 51
    refute_includes submitted, withdrawn.address
    assert_equal "unsubscribed", deliveries.fetch(50).reload.suppression_reason
    assert_equal "provider_accepted", deliveries.fetch(51).reload.status
    assert_equal "approval_invalid", deliveries.last.reload.suppression_reason
    assert_equal 51, DeliveryAttempt.where(delivery: deliveries).count
    assert_equal 51, handoff_grant_joins
    warn "SELECTs=#{selects} permission_reads=#{permission_reads} handoff_grant_joins=#{handoff_grant_joins}" if ENV["REPORT_DISPATCH_QUERIES"] == "1"
    assert_operator permission_reads, :>, 0
    assert_operator permission_reads, :<=, deliveries.size
    assert_operator selects, :<, deliveries.size**2
  end

  test "editing another eligible reader's personalized input invalidates the first claim" do
    other = add_sample(1)
    approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    other.contact.update!(name: "Birch")
    submit
    assert_equal "superseded", approval.reload.status
    assert_equal [ "approval_invalid" ], @broadcast.deliveries.distinct.pluck(:suppression_reason)
    assert_not_requested :post, ENDPOINT
  end

  test "segment preview keeps count and samples together while a contact leaves" do
    segment = preview_segment
    id = @identity.contact_id
    change = -> { Contact.find(id).update!(locale: "zh-CN") }
    preview = during_preview("Contact Count", change) { segment.preview }
    assert_equal 1, preview[:count]
    assert_equal [ id ], preview[:samples].pluck(:id)
    assert_equal({ count: 0, samples: [] }, Contact.uncached { segment.preview })
  end

  test "segment preview allows a withdrawal before checking eligibility and never authorizes a send" do
    @broadcast.update!(segment: preview_segment)
    audience = Broadcasts::Audience.new(@broadcast)
    target = TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes"))
    withdraw = -> { TopicUnsubscribe.record!(target) }
    first = during_preview("ChannelIdentity Load", withdraw) { audience.segment_review }
    assert_predicate first, :ready?
    refreshed = Contact.uncached { audience.segment_review }
    assert_equal [ 1, 0, { unsubscribed: 1 } ], [ refreshed.count, refreshed.eligible, refreshed.issues ]
    assert_raises(Broadcast::InvalidRecipient) { BroadcastApproval.submit!(@broadcast, @user) }
    assert_empty @broadcast.broadcast_approvals
    assert_empty @broadcast.deliveries
    assert_not_requested :post, ENDPOINT
  end

  test "segment growth after the first accepted submission leaves only the three original readers" do
    prepare_segment_claims
    original = @approval.snapshot
    Broadcasts::SubmitDelivery.call(@claims.first)
    assert_equal "provider_accepted", @claims.first.reload.status
    newcomer = add_sample(3, select_recipient: false)
    assert_equal 4, @broadcast.segment.preview.fetch(:count)
    assert @approval.reload.matches_draft?
    assert_equal :ok, @approval.decide!(@user, "approved")
    assert_equal original.map(&:first), @approval.check_frozen_recipients!.pluck(:contact_id)

    2.times { submit }
    assert_equal "approved", @approval.reload.status
    assert_equal original, @approval.snapshot
    assert_equal @readers.map(&:address).sort, @submitted.sort
    assert_equal 3, @broadcast.deliveries.where(status: "provider_accepted").count
    refute @broadcast.deliveries.exists?(contact_id: newcomer.contact_id)
  end

  test "leaving the approved segment after the first attempt skips only that reader" do
    prepare_segment_claims
    Broadcasts::SubmitDelivery.call(@claims.first)
    @readers.second.contact.update!(locale: "zh-CN")
    assert_segment_skip "outside_segment"
  end

  test "changing personalized content after the first attempt skips only that reader" do
    prepare_segment_claims
    Broadcasts::SubmitDelivery.call(@claims.first)
    @readers.second.contact.update!(name: "Updated")
    assert_segment_skip "personalization_changed"
  end

  test "a committed unknown freezes the segment without replaying the attempt or overriding withdrawal" do
    prepare_segment_claims
    hold_at_attempt(after_commit: true) { submit }
    assert_empty @submitted
    attempt = @claims.first.delivery_attempts.sole
    assert_nil attempt.responded_at
    add_sample(3, select_recipient: false)
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@readers.second, topic: "notes")))

    2.times { submit }
    assert_equal "approved", @approval.reload.status
    assert_equal [ @readers.third.address ], @submitted
    assert_equal "unknown", @claims.first.reload.status
    assert_equal attempt, @claims.first.delivery_attempts.sole
    assert_equal "unsubscribed", @claims.second.reload.suppression_reason
    assert_equal 3, @broadcast.deliveries.count
  end

  test "segment growth after a rolled back first attempt still invalidates every pending claim" do
    prepare_segment_claims
    hold_at_attempt { submit }
    assert_empty DeliveryAttempt.where(delivery: @claims)
    add_sample(3, select_recipient: false)

    submit
    assert_equal "superseded", @approval.reload.status
    assert_equal [ "approval_invalid" ], @broadcast.deliveries.distinct.pluck(:suppression_reason)
    assert_empty DeliveryAttempt.where(delivery: @claims)
    assert_empty @submitted
  end

  test "segment replacement after rejection blocks retry for the departing reader only" do
    replace_member_after_rejection(0)
    assert_nil retry_rejected
    2.times { submit }

    assert_equal "failed", @delivery.reload.status
    assert_equal @attempt, @delivery.delivery_attempts.sole
    assert_equal "MessageRejected", @attempt.reload.rejection_code
    assert_equal @readers.drop(1).map(&:address), @submitted
    assert_equal %w[provider_accepted provider_accepted], @claims.drop(1).map { |claim| claim.reload.status }
    assert_requested :post, ENDPOINT, times: 3
    assert_frozen_segment_after_rejection
  end

  test "segment replacement after rejection allows one explicit retry for a remaining reader" do
    replace_member_after_rejection(1)
    retried = retry_rejected
    assert_equal @attempt.id, retried.retry_of_id
    assert_equal @user.id, retried.authorized_by_id
    assert_nil retry_rejected
    assert_segment_skip "outside_segment"

    assert_equal "provider_accepted", @delivery.reload.status
    assert_equal [ @attempt.id, retried.id ], @delivery.delivery_attempts.order(:id).ids
    assert_equal "MessageRejected", @attempt.reload.rejection_code
    assert_requested :post, ENDPOINT, times: 3
    assert_frozen_segment_after_rejection
  end

  test "a personal edit after rejection blocks retry without replacing the original result" do
    reject_delivery
    @identity.contact.update!(name: "Changed")
    assert_nil retry_rejected
    assert_equal "approved", @approval.reload.status
    assert_equal "failed", @delivery.reload.status
    assert_equal @attempt, @delivery.delivery_attempts.sole
    assert_requested :post, ENDPOINT, times: 1
  end

  test "reviewing the frozen audience after a submission explains individual changes in both languages" do
    prepare_segment_claims
    Broadcasts::SubmitDelivery.call(@claims.first)
    @readers.second.contact.update!(locale: "zh-CN")
    @readers.third.contact.update!(name: nil)
    sign_in_for_report
    submit

    { "en" => [ "No longer in the approved segment", "Personalized content changed" ],
      "zh-CN" => [ "已不符合获批分群条件", "个性化内容已变化" ] }.each do |locale, reasons|
      @user.update!(locale: locale)
      get @report_path
      token = css_select('meta[name="csrf-token"]').sole["content"]
      post eligibility_workspace_broadcast_approval_path(@workspace, @broadcast, @approval),
        params: { authenticity_token: token }
      assert_response :ok
      checks = '#delivery-report + form.contact-lookup[method="get"] + section .identity-row'
      assert_select checks, count: 3
      reasons.each do |reason|
        assert_select "#{checks} span", text: /#{Regexp.escape(reason)}/
        assert_select "#delivery-report article p", text: /#{Regexp.escape(reason)}/
      end
    end
    assert_equal "approved", @approval.reload.status
    assert_equal [ @readers.first.address ], @submitted
  end

  test "a rule change after an accepted submission still invalidates every remaining claim" do
    prepare_segment_claims
    Broadcasts::SubmitDelivery.call(@claims.first)
    @broadcast.segment.update!(predicate: {
      op: "AND", rules: [ { field: "contacts.locale", operator: "neq", value: "fr" } ]
    })

    submit
    assert_equal "superseded", @approval.reload.status
    assert_equal [ "approval_invalid", "approval_invalid" ], @claims.drop(1).map { |row| row.reload.suppression_reason }
    assert_equal [ @readers.first.address ], @submitted
  end

  test "unconfirmed reports distinguish a recorded attempt from proof of submission in both languages" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(body: { MessageId: "unexpected" })
    hold_at_attempt(after_commit: true) { submit }
    sign_in_for_report
    attempt = @delivery.reload.delivery_attempts.sole.attributes

    { "en" => [ /Resuming dispatch will not retry/, /An attempt record does not prove that SES received/ ],
      "zh-CN" => [ /恢复投递不会重发/, /尝试记录不能证明 SES 已收到/ ] }.each do |locale, (hold, explanation)|
      @user.update!(locale: locale)
      get @report_path
      assert_select "#delivery-report [role=status]", text: hold
      assert_select "#delivery-report p", text: explanation, count: 0
      [ {}, { "X-RelayMill-Report" => "refresh" } ].each do |headers|
        get @report_path, params: { results: "unconfirmed" }, headers: headers
        assert_response :success
        assert_select "#delivery-report [role=status]", text: hold
        assert_select "#delivery-report p", text: explanation, count: 1
        assert_select "#delivery-report .attempt-history", count: 1
        number = attempt.fetch("id")
        label = locale == "en" ? "Attempt ##{number} · View history" : "尝试 ##{number} · 查看记录"
        assert_select ".attempt-history a[aria-label=?][href=?]", label, "#{@report_path}?attempt=#{number}#delivery-report"
        assert_select "#delivery-report form", count: 0
      end
    end
    assert_equal attempt, @delivery.reload.delivery_attempts.sole.attributes
    assert_not_requested :post, ENDPOINT
  end

  test "paused reports explain pending claims after a withdrawal without authorizing submission" do
    prepare_delivery
    sign_in_for_report
    summary = workspace_broadcast_path(@workspace, @broadcast)
    paths = { summary => "#delivery-summary", @report_path => "#delivery-report" }
    guidance = /Check current permissions and recent opt-outs before resuming/
    paths.each do |path, section|
      get path
      assert_select "#{section} p", text: guidance, count: 0
    end

    with_dispatch_pause do
      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "notes")))
      paths.each do |path, section|
        get path, headers: { "X-RelayMill-Report" => "refresh" }
        assert_response :success
        assert_select "#{section} p", text: guidance, count: 1
        assert_select "#{section} form", count: 0
      end
      assert_equal "claiming", @delivery.reload.status
      assert_nil @delivery.delivery_attempt
    end

    submit
    assert_suppressed
    assert_equal "unsubscribed", @delivery.suppression_reason
    with_dispatch_pause do
      paths.each do |path, section|
        get path
        assert_select "#{section} p", text: guidance, count: 0
      end
    end
  end

  test "awaiting submission excludes unknown attempts and follows a shrinking second page" do
    use_smtp
    26.times { |index| add_sample(index) }
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    deliveries = @broadcast.deliveries.order(:id).to_a
    assert_equal 27, deliveries.size
    assert Broadcasts::SubmitDelivery.new(deliveries.first).claim
    @workspace.memberships.sole.update!(role: "viewer", approver: false)
    @user.update!(locale: "zh-CN")
    sign_in_for_report
    refresh = with_dispatch_pause do
      get workspace_broadcast_path(@workspace, @broadcast)
      assert_select "#delivery-summary p", text: /恢复投递前，请核对当前许可和最新退订记录/, count: 1
      pending = css_select(".delivery-summary a").find { |link| link.text == "待提交 26 人" }
      assert pending, "Missing pending submission link"
      get pending["href"]
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "#delivery-report p", text: /恢复投递前，请核对当前许可和最新退订记录/, count: 1
      assert_select "#delivery-report details[open] article", count: 25
      assert_select "#delivery-report .attempt-history, #delivery-report form", count: 0
      assert_select "#delivery-report h3", text: /已在本地领取/, count: 25
      assert_select "#delivery-report a", text: "只看待确认"
      assert_select "#delivery-report a", text: "只看已受理无反馈", count: 0
      more = css_select("#delivery-report a").find { |link| link.text == "查看更多结果" }
      get more["href"]
      assert_select "#delivery-report article", count: 1
      assert_select "#delivery-report h3", text: "联系人 ##{deliveries.last.contact_id} · 已在本地领取"
      href = css_select("#delivery-report .report-refresh a").sole["href"]
      assert_equal more["href"].delete_suffix("#delivery-report"), href
      href
    end

    assert Broadcasts::SubmitDelivery.new(deliveries.last).claim
    get refresh, headers: { "X-RelayMill-Report" => "refresh" }
    assert_response :success
    assert_select "#delivery-report details[open] article", count: 0
    assert_select "#delivery-report p", text: "本页没有符合条件的结果。"
    assert_select "#delivery-report .delivery-rows > p.field-help", count: 0
    back = css_select("#delivery-report a").find { |item| item.text == "返回筛选结果首页" }
    assert back
    assert_equal workspace_broadcast_approval_path(@workspace, @broadcast, @approval,
      results: "awaiting_submission", anchor: "delivery-report"), back["href"]
    get back["href"]
    assert_response :success
    assert_select "#delivery-report details[open] article", count: 25
    assert_select "#delivery-report h3", text: /已在本地领取/, count: 25
    assert_select "#delivery-report .attempt-history, #delivery-report form", count: 0
    assert_select "#delivery-report a", text: "返回筛选结果首页", count: 0
    get css_select("#delivery-report a").find { |link| link.text == "只看待确认" }["href"]
    assert_select "#delivery-report .attempt-history", count: 2
    assert_select "#delivery-report form", count: 0
    assert_equal 2, DeliveryAttempt.where(delivery: deliveries).count
    assert_not_requested :post, ENDPOINT
  end

  test "recipient results page through the approval and find unconfirmed attempts without submitting" do
    Broadcasts::DeliveryReport::PAGE_SIZE.times { |index| add_sample(index) }
    previous = schedule_broadcast
    previous.revoke!(@user)
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    last = @broadcast.deliveries.order(:id).last
    assert Broadcasts::SubmitDelivery.new(last).claim
    @workspace.memberships.sole.update!(role: "viewer", approver: false)
    sign_in_for_report
    get workspace_broadcast_approval_path(@workspace, @broadcast, previous)
    assert_select "#delivery-report article", count: 0
    get @report_path
    assert_select "#delivery-report article", count: Broadcasts::DeliveryReport::PAGE_SIZE
    assert_select "#delivery-report p", text: /1 awaiting confirmation/
    filter = css_select("#delivery-report a").find { |link| link.text == "Show only unconfirmed" }
    more = css_select("#delivery-report a").find { |link| link.text == "More results" }
    [ more, filter ].each do |link|
      get link["href"]
      assert_equal link["href"].delete_suffix("#delivery-report"), css_select("#delivery-report .report-refresh a").sole["href"]
      assert_select "#delivery-report details[open] article", count: 1
      assert_select "#delivery-report h3", text: "Contact ##{last.contact_id} · Awaiting confirmation"
      assert_select "#delivery-report p", text: "No local result recorded."
      assert_select "#delivery-report button", count: 0
    end
    get workspace_broadcast_approval_path(@workspace.id + 1, @broadcast, @approval), params: { results: "unconfirmed" }
    assert_response :not_found
    get workspace_broadcast_approval_path(@workspace.id + 1, @broadcast, @approval), headers: { "X-RelayMill-Report" => "refresh" }
    assert_response :not_found
    assert_not_requested :post, ENDPOINT
  end

  test "an early verified receipt survives an inconclusive SDK return and records both outcomes" do
    prepare_delivery
    with_certificate do
      stub_request(:post, ENDPOINT).to_return do
        @attempt = @delivery.reload.delivery_attempt
        post_notification(receipt("Delivery"))
        assert_response :no_content
        assert_nil @attempt.reload.responded_at
        { status: 503 }
      end
      2.times { submit }
      assert_requested :post, ENDPOINT, times: 1
      assert_equal "delivered", @delivery.reload.status
      assert_equal "msg-1", @attempt.reload.provider_message_id
      assert_equal "unknown", @attempt.outcome
      assert_predicate @attempt.responded_at, :present?
      assert_no_changes -> { @attempt.reload.responded_at } do
        @attempt.record_response!("provider_accepted", "msg-1")
      end
      assert_equal "unknown", @attempt.outcome
    end
  end

  private

  def assert_incomplete_test_copy(reason)
    TestLogAudit.watch(:operator_login, @user.email_address, @password)
    sign_in_for_report
    hint = I18n.t!("mail_preview.#{reason}", locale: @user.locale)
    assert_no_difference TEST_COPY_COUNTS do
      copy = Broadcasts::TestCopy.new(@broadcast, @user)
      refute copy.ready?
      assert_nil copy.revision
      get workspace_broadcast_preview_path(@workspace, @broadcast, copy: "test")
      assert_response :success
      assert_select ".test-copy p", text: hint
      assert_select ".test-copy button, .test-copy input[name=revision]", count: 0
      post test_email_workspace_broadcast_preview_path(@workspace, @broadcast),
        params: { authenticity_token: css_select("meta[name=csrf-token]").sole["content"], copy: "test" }
      assert_response :see_other
      follow_redirect!
      assert_select "[role=alert]", text: hint
      assert_select ".test-copy button", count: 0
    end
    assert_not_requested :post, ENDPOINT
  end

  def preview_segment
    @identity.contact.update!(locale: "en")
    @workspace.segments.create!(name: "Preview", predicate: {
      op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ]
    })
  end

  def during_preview(query, write)
    reader = Thread.current
    committed = false
    observe = lambda do |*args|
      next if committed || Thread.current != reader || args.last[:name] != query || args.last[:cached]

      Thread.new { Contact.connection_pool.with_connection { write.call } }.value
      committed = true
    end
    result = ActiveSupport::Notifications.subscribed(observe, "sql.active_record") { yield }
    assert committed
    result
  end

  def prepare_segment_claims
    @readers = [ @identity, add_sample(1, select_recipient: false), add_sample(2, select_recipient: false) ]
    @broadcast.update!(segment: @workspace.segments.create!(name: "English readers", predicate: {
      op: "AND", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ]
    }))
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    @claims = @broadcast.deliveries.order(:id).to_a
    assert_equal @readers.map(&:id), @claims.map(&:channel_identity_id)
    @submitted = []
    stub_request(:post, ENDPOINT).to_return do |request|
      @submitted << JSON.parse(request.body).dig("Destination", "ToAddresses").sole
      { body: { MessageId: "segment-#{@submitted.size}" }.to_json }
    end
  end

  def replace_member_after_rejection(index)
    prepare_segment_claims
    @original_snapshot = @approval.snapshot
    @delivery = @claims.first
    refusal = stub_request(:post, ENDPOINT).to_return_json(status: 400,
      headers: { "x-amzn-errortype" => "MessageRejected" }, body: { message: "Declined" })
    Broadcasts::SubmitDelivery.call(@delivery)
    remove_request_stub(refusal)
    @attempt = @delivery.reload.delivery_attempts.sole
    assert @delivery.retryable?
    assert_equal "MessageRejected", @attempt.rejection_code

    @readers.fetch(index).contact.update!(locale: "zh-CN")
    @replacement = add_sample(3, select_recipient: false)
    assert_equal 3, @broadcast.segment.preview.fetch(:count)
  end

  def assert_frozen_segment_after_rejection
    assert_equal "approved", @approval.reload.status
    assert_equal @original_snapshot, @approval.snapshot
    assert_equal @claims.map(&:id), @broadcast.deliveries.order(:id).ids
    refute @broadcast.deliveries.exists?(contact_id: @replacement.contact_id)
  end

  def assert_segment_skip(reason)
    2.times { submit }
    assert_equal "approved", @approval.reload.status
    assert_equal [ @readers.first.address, @readers.third.address ], @submitted
    assert_equal "suppressed", @claims.second.reload.status
    assert_equal reason, @claims.second.suppression_reason
    assert_empty @claims.second.delivery_attempts
    assert_equal "provider_accepted", @claims.third.reload.status
  end

  def add_sample(index, select_recipient: true)
    contact = @workspace.contacts.build(name: "Sample")
    identity = contact.build_identity(channel_type: "email", address: "sample#{index}@example.test")
    identity.subscribed = true
    contact.save!
    identity.marketing_permissions.create!(address_version: 1, topic: "notes", granted_at: 1.day.ago, recorded_by: @user, source: "Fixture")
    @broadcast.add_recipient!(contact_id: contact.id, identity_id: identity.id) if select_recipient
    identity
  end

  def reject_delivery
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(status: 400, headers: { "x-amzn-errortype" => "MessageRejected" },
      body: { message: "private provider detail" })
    2.times { submit }
    @attempt = @delivery.reload.delivery_attempt
    assert_equal "failed", @delivery.status
    assert_equal "MessageRejected", @attempt.rejection_code
    assert_requested :post, ENDPOINT, times: 1
  end

  def retry_rejected
    Broadcasts::SubmitDelivery.retry_failed(@delivery, attempt_id: @attempt.id, user: @user)
  end

  def use_smtp(**overrides)
    @smtp = { enabled: true, host: "smtp.example.test", ipv4: "93.184.216.34", port: 587,
      username: SecureRandom.hex(8), password: SecureRandom.hex(20),
      from_address: "sender@example.test", reply_to: "reply@example.test" }.merge(overrides)
    Rails.application.config.x.smtp_channels = { "workspace_#{@workspace.id}": @smtp }
    @account = RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id).activate!(@workspace)
    @smtp[:marketing] = @settings.slice(:enabled, :postal_address, :public_origin, :dkim_headers_verified, :postal_address_verified)
      .merge(channel_revision: @account.updated_at.utc.iso8601(6))
    @broadcast.update!(channel_account: @account)
  end

  def sign_in_for_report
    @report_path = workspace_broadcast_approval_path(@workspace, @broadcast, @approval) if @approval
    get new_session_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
    assert_response :redirect
  end

  def hold_at_attempt(after_commit: false)
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    pause = -> { ENV["RELAYMILL_PAUSE_DISPATCH"] = "1" }
    listener = lambda do |event|
      next unless event.payload[:name] == "DeliveryAttempt Create"
      after_commit ? ActiveRecord.after_all_transactions_commit(&pause) : pause.call
    end
    ActiveSupport::Notifications.subscribed(listener, "sql.active_record") { yield }
    assert Broadcasts.dispatch_paused?
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  def with_dispatch_pause
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    yield
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  def assert_suppressed
    assert_equal "suppressed", @delivery.reload.status
    assert_nil @delivery.delivery_attempt
    assert_not_requested :post, ENDPOINT
  end

  def schedule_broadcast(broadcast = @broadcast)
    approval = BroadcastApproval.submit!(broadcast, @user)
    assert_equal :ok, approval.decide!(@user, "approved")
    assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@user)
    approval
  end

  def stopped_snapshot(dir, name)
    path = File.join(dir, name)
    Delivery.connection_pool.with_connection { |db| db.raw_connection.execute("VACUUM INTO ?", [ path ]) }
    path
  end

  # Commit through a separate connection after the snapshot is open. A
  # second read on the original snapshot would still see the old consent.
  def withdraw_during_handoff(identity)
    token = TopicUnsubscribe.issue(identity, topic: "notes")
    owner = Thread.current
    changed = false
    watch = lambda do |event|
      next unless Thread.current == owner && !changed && event.payload[:sql].include?('JOIN "marketing_permissions"')

      changed = true
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do
          TopicUnsubscribe.record!(TopicUnsubscribe.resolve(token))
        end
      end.value
    end
    ActiveSupport::Notifications.subscribed(watch, "sql.active_record") { submit }
    assert changed
    assert identity.reload.topic_opted_out?("notes")
  end

  def prepare_delivery
    @approval = schedule_broadcast
    DispatchScheduledBroadcastsJob.perform_now
    @delivery = @broadcast.deliveries.sole
  end

  def submit
    SubmitMarketingDeliveriesJob.perform_now
  end
end
