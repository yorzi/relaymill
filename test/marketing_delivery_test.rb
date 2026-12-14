require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

class MarketingDeliveryTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false
  include WebMock::API
  ENDPOINT = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"

  setup do
    @workspace = Workspace.create!(name: "Studio")
    @user = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(16))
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
    Rails.application.config.x.ses_marketing = {}
    # These checks need real transaction boundaries, so clean up only their own workspace.
    ids = Delivery.where(workspace_id: @workspace.id).select(:id)
    attempts = DeliveryAttempt.where(delivery_id: ids)
    DeliveryReceipt.where(delivery_attempt_id: attempts.select(:id)).delete_all
    attempts.delete_all
    [ Delivery, BroadcastRecipient, Suppression, AddressSuppression, ContactTopicOptOut ].each { |model| model.where(workspace_id: @workspace.id).delete_all }
    BroadcastApproval.where(broadcast_id: @broadcast.id).delete_all
    MarketingPermission.where(channel_identity_id: ChannelIdentity.where(workspace_id: @workspace.id).select(:id)).delete_all
    @workspace.destroy!
    @user.destroy!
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

  test "a definite rejection records failure without automatic retries" do
    prepare_delivery
    stub_request(:post, ENDPOINT).to_return_json(status: 400, body: { message: "Rejected" })
    2.times { submit }
    assert_equal "failed", @delivery.reload.status
    assert_requested :post, ENDPOINT, times: 1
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

  def with_dispatch_pause
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    yield
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  def with_certificate
    original = ENV["SSL_CERT_FILE"]
    @key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=sns.eu-west-1.amazonaws.com")
    cert.public_key = @key.public_key
    cert.not_before = Time.current - 5.minutes
    cert.not_after = Time.current + 5.minutes
    cert.sign(@key, OpenSSL::Digest::SHA256.new)
    @cert_url = "https://sns.eu-west-1.amazonaws.com/SimpleNotificationService-local.pem"
    @settings[:signing_certificates] = { @cert_url => cert.to_pem }
    Tempfile.create("synthetic-trust") do |file|
      file.write(cert.to_pem)
      file.flush
      ENV["SSL_CERT_FILE"] = file.path
      yield
    end
  ensure
    ENV["SSL_CERT_FILE"] = original
  end

  def receipt(type)
    { "eventType" => type, "mail" => { "sendingAccountId" => "123456789012", "source" => @account.from_address,
      "destination" => [ @identity.address ], "messageId" => "msg-1", "tags" => { "relaymill_attempt" => [ @attempt.reference ] } },
      "delivery" => { "recipients" => [ @identity.address ] },
      "complaint" => { "complainedRecipients" => [ { "emailAddress" => @identity.address } ] },
      "bounce" => { "bounceType" => "Permanent", "bouncedRecipients" => [ { "emailAddress" => @identity.address } ] } }
  end

  def post_notification(event, id: SecureRandom.uuid, account: @account)
    body = { "Message" => event.to_json, "MessageId" => id, "Timestamp" => Time.current.iso8601,
      "TopicArn" => @settings[:topic_arn], "Type" => "Notification" }
    signed = body.flatten.join("\n") + "\n"
    body.merge!("SignatureVersion" => "2", "SigningCertURL" => @cert_url,
      "Signature" => Base64.strict_encode64(@key.sign("SHA256", signed)))
    yield body if block_given?
    post "/ses/notifications/#{account.id}", params: body.to_json, headers: { "Content-Type" => "text/plain" }
  end

  def assert_suppressed
    assert_equal "suppressed", @delivery.reload.status
    assert_nil @delivery.delivery_attempt
    assert_not_requested :post, ENDPOINT
  end

  def prepare_delivery
    @approval = BroadcastApproval.submit!(@broadcast, @user)
    assert_equal :ok, @approval.decide!(@user, "approved")
    assert_equal :ok, Broadcasts::Schedule.new(@approval).register!(@user)
    DispatchScheduledBroadcastsJob.perform_now
    @delivery = @broadcast.deliveries.sole
  end

  def submit
    SubmitMarketingDeliveriesJob.perform_now
  end
end
