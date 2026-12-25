require_relative "../config/environment"
require "rails/test_help"
require "active_support/testing/constant_stubbing"
require "webmock/minitest"
require_relative "support/sequence_host"
require_relative "support/local_smtp"
require_relative "support/signed_notification"
require_relative "../db/migrate/20261214000700_identify_sequence_deliveries"
require_relative "support/after_marketing_attempt"

class SequenceDispatchTest < ActionDispatch::IntegrationTest
  include SequenceHost
  include ActiveSupport::Testing::ConstantStubbing
  include WebMock::API
  include SignedNotification
  include AfterMarketingAttempt

  ENDPOINT = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"

  test "retry authority lost between commit and transport holds only the new sequence attempt" do
    start_three(response: :reject)
    original = @a.deliveries.sole
    failed = original.delivery_attempt
    after_marketing_attempt(-> { @membership.update!(role: "viewer") }) { retry_step(original, failed) }
    dispatch
    assert_counts [ 0, 0, 0 ]
    assert_equal "unknown", original.reload.status
    assert_equal failed.id, original.delivery_attempt.retry_of_id
    assert_equal 2, original.delivery_attempts.count
    assert_equal 1, @a.reload.current_step.position
    refute original.retryable?
  end

  test "sequence holds a withdrawal between commit and transport" do
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    travel 5.minutes
    entry = entries.sole
    accept_requests
    after_marketing_attempt(-> { withdraw_first }) { dispatch }
    dispatch
    assert_not_requested :post, ENDPOINT
    assert_equal "stopped", entry.reload.status
    delivery = entry.deliveries.sole
    assert_equal "unknown", delivery.status
    assert_equal "unknown", delivery.delivery_attempts.sole.outcome
    refute delivery.retryable?
  end

  test "unknown isolates A from B and C through stale jobs and unmatched notices" do
    start_three
    attempt = @a.deliveries.sole.delivery_attempt
    refute notice(attempt, reference: SecureRandom.uuid)
    refute notice(attempt, address: @readers.second.address)
    refute notice(attempt, topic: "arn:aws:sns:eu-west-1:123456789012:other")
    assert_empty attempt.delivery_receipts
    assert_equal :ok, @a.change!(@user, "pause")
    assert_equal :ok, @a.change!(@user, "resume")
    travel 1.hour
    race(2) { dispatch }
    assert_counts [ 0, 1, 1 ]
    assert_equal "unknown", @a.deliveries.sole.status
    assert_equal [ "running", "completed", "completed" ], [ @a, @b, @c ].map { |entry| entry.reload.status }
    assert_nil Sequences::Dispatch.retry_failed(attempt.delivery, attempt_id: attempt.id, user: @user)
    assert_equal 1, @a.current_step.position
  end

  test "concurrent matching evidence advances once with original timing before delivery feedback" do
    start_three
    attempt = @a.deliveries.sole.delivery_attempt
    race(4) { |i| i.even? ? dispatch : notice(DeliveryAttempt.find(attempt.id)) }
    assert_equal 1, attempt.delivery_receipts.count
    assert_equal "provider_accepted", attempt.delivery.reload.status
    assert_equal 2, @a.reload.current_step.position
    assert_equal @event_time + 60.minutes, @a.due_at
    travel_to @a.due_at - 1.second
    dispatch
    assert_counts [ 0, 0, 0 ]
    travel 1.second
    race(3) { |i| i.zero? ? notice(attempt) : dispatch }
    assert notice(attempt, id: "late", type: "Delivery")
    assert_equal "delivered", attempt.delivery.reload.status
    assert_equal "completed", @a.reload.status
    assert_equal 2, @a.deliveries.count
    assert_equal 2, @sequence.reload.used
    dispatch
    assert_counts [ 1, 1, 1 ]
  end

  test "revocation preserves the original evidence and halts A and B only" do
    start_three
    assert_equal :ok, @approval.decide!(@user, "revoked")
    confirm_late [ 0, 0, 1 ]
    assert_equal %w[revoked revoked], entries.pluck(:reason)
  end

  test "term expiration prevents late evidence advancing either member" do
    start_three(expiry: 30.minutes.from_now)
    travel 30.minutes
    confirm_late [ 0, 0, 1 ]
    assert_equal %w[expired expired], entries.pluck(:reason)
  end

  test "topic withdrawal before the receipt stops only A" do
    start_three
    withdraw_first
    confirm_late [ 0, 1, 1 ]
    assert_equal "suppressed", @a.reload.reason
  end

  test "manual email opt-out stops matching running and paused sequences without retrying late acceptance" do
    start_three
    identity = @readers.first
    options = { contact: identity.contact, identity: identity, address_version: identity.address_version.to_s,
      member: @membership, source: "phone" }
    assert_equal :ok, @c.change!(@user, "pause")
    assert_no_difference("MarketingPermission.count") do
      assert_equal :saved, ManualEmailOptOut.record!(**options, scope: "topic", topic: "welcome") { true }
      assert_equal "suppressed", @a.reload.reason
      assert_equal "paused", @c.reload.status
      assert_equal :saved, ManualEmailOptOut.record!(**options, scope: "all", topic: nil) { true }
      assert_equal "suppressed", @c.reload.reason
    end
    confirm_late [ 0, 1, 0 ]
    assert_equal %w[stopped completed stopped], [ @a, @b, @c ].map { |entry| entry.reload.status }
  end

  test "expanding a withdrawal stops both topics for the same reader even with late acceptance" do
    start_three
    path = unsubscribe_path(token: TopicUnsubscribe.issue(@readers.first, topic: "welcome"))
    assert_no_difference("MarketingPermission.count") do
      post path, params: { "List-Unsubscribe" => "One-Click" }
      assert_equal "suppressed", @a.reload.reason
      get path
      assert_select "details button[name=unsubscribe_all]"
      assert_equal "running", @c.reload.status
      post path, params: { unsubscribe_all: "yes" }
      assert_response :success
      assert_equal "suppressed", @c.reload.reason
    end
    confirm_late [ 0, 1, 0 ]
    assert_equal %w[stopped completed stopped], [ @a, @b, @c ].map { |entry| entry.reload.status }
  end

  test "late acceptance past the planned time allows one catch up within the deadline" do
    start_three
    travel 1.hour
    confirm_late [ 1, 1, 1 ], wait: false
    assert_equal @event_time + 60.minutes, @a.reload.due_at
    assert_equal "completed", @a.status
  end

  test "a missed explicit step deadline is terminal even without a sweep" do
    start_three(deadline: 61)
    travel_to @event_time + 61.minutes
    confirm_late [ 0, 0, 1 ], wait: false
    assert_equal %w[step_expired step_expired], entries.pluck(:reason)
  end

  test "withdrawal between acceptance and the worker wins even if evidence repeats" do
    start_three
    assert notice(@a.deliveries.sole.delivery_attempt)
    assert_equal 2, @a.reload.current_step.position
    withdraw_first
    confirm_late [ 0, 1, 1 ]
  end

  test "withdrawal of approval between acceptance and the worker prevents step two" do
    start_three
    assert notice(@a.deliveries.sole.delivery_attempt)
    assert_equal :ok, @approval.decide!(@user, "revoked")
    confirm_late [ 0, 0, 1 ]
  end

  test "a correlated explicit refusal after timeout needs an authorized retry of the original delivery" do
    start_three
    original = @a.deliveries.sole
    attempt = original.delivery_attempt
    refute Ses::ReconcileRejection.call(@account, Timeout::Error.new)
    refute Ses::ReconcileRejection.call(@account, refusal(attempt, address: @readers.second.address))
    refute Ses::ReconcileRejection.call(@account, refusal(attempt, status: 500))
    refute Ses::ReconcileRejection.call(@account, refusal(attempt, status: 429))
    refute Ses::ReconcileRejection.call(@account, refusal(attempt, reference: SecureRandom.uuid))
    refute Ses::ReconcileRejection.call(@account, refusal(attempt, set: "other"))
    refute Ses::ReconcileRejection.call(@account, refusal(attempt, source: "other@example.test"))
    assert_equal "unknown", original.reload.status
    assert_empty attempt.delivery_receipts
    evidence = refusal(attempt)
    2.times { assert Ses::ReconcileRejection.call(@account, evidence) }
    assert_equal "not_accepted/MessageRejected", attempt.delivery_receipts.sole.event
    assert_equal "unknown", attempt.reload.outcome
    assert_equal "failed", original.reload.status
    assert original.retryable?
    travel 1.hour
    2.times { dispatch }
    assert_counts [ 0, 1, 1 ]
    @membership.update!(approver: false)
    assert_raises(BroadcastApproval::Forbidden) { retry_step(original, attempt) }
    @membership.update!(approver: true)
    accept_requests
    results = race(2) { retry_step(Delivery.find(original.id), attempt) }
    assert_equal 1, results.compact.size
    assert_nil retry_step(original, attempt)
    assert_equal [ original.id, attempt.id, @user.id ], results.compact.sole.values_at(:delivery_id, :retry_of_id, :authorized_by_id)
    assert_equal 2, @a.reload.current_step.position
    2.times { dispatch }
    assert_counts [ 1, 1, 1 ], first: [ 2, 1, 1 ]
    assert_equal "completed", @a.reload.status
    assert_equal 2, original.delivery_attempts.count
    assert_equal 2, @a.deliveries.count
  end

  test "a verified send on a refused attempt closes the retry path, with no new attempt" do
    start_three(response: :reject)
    first = @a.deliveries.sole
    assert first.retryable?
    attempt = first.delivery_attempt
    assert notice(attempt)
    assert_nil retry_step(first, attempt)
    assert_equal "failed", attempt.reload.outcome
    assert_equal "provider_accepted", first.reload.status
    travel 1.hour
    dispatch
    assert_counts [ 1, 1, 1 ]
  end

  test "restore review during attempt creation leaves the sequence step available for a fresh check" do
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    travel 5.minutes
    entry = entries.sole
    accept_requests
    hold = ->(event) { ENV["RELAYMILL_RESTORE_REVIEW"] = "1" if event.payload[:name] == "DeliveryAttempt Create" }
    ActiveSupport::Notifications.subscribed(hold, "sql.active_record") { dispatch }
    assert Broadcasts.dispatch_paused?
    assert_not_requested :post, ENDPOINT
    assert_empty entry.reload.deliveries
    assert_equal 1, entry.current_step.position
    assert_equal "running", entry.status

    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
    2.times { dispatch }
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "provider_accepted", entry.reload.deliveries.sole.status
    assert_equal 2, entry.current_step.position
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "manual and recovery pauses retain accepted evidence without permission to advance" do
    start_three
    @a.change!(@user, "pause")
    attempt = @a.deliveries.sole.delivery_attempt
    assert notice(attempt)
    dispatch
    assert_equal 1, @a.reload.current_step.position
    assert_equal :ok, @a.change!(@user, "resume")
    travel 1.hour
    prior = ENV["RELAYMILL_PAUSE_DISPATCH"]
    begin
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      dispatch
      assert notice(attempt, type: "Delivery", id: "next")
      assert_equal 1, @a.reload.current_step.position
      assert_equal "delivered", @a.deliveries.sole.status
      assert_counts [ 0, 0, 0 ]
    ensure
      ENV["RELAYMILL_PAUSE_DISPATCH"] = prior
    end
    dispatch
    assert_equal 2, @a.reload.current_step.position
    assert_equal @event_time + 60.minutes, @a.due_at
    dispatch
    assert_counts [ 1, 1, 1 ]
  end

  test "an address change is checked after first acceptance" do
    start_three
    assert notice(@a.deliveries.sole.delivery_attempt)
    @readers.first.update!(address: "another@example.test")
    travel 1.hour
    dispatch
    assert_counts [ 0, 1, 0 ]
    assert_equal "identity_changed", @a.reload.reason
    assert_equal "identity_changed", @c.reload.reason
  end

  test "SMTP acceptance without a message ID unlocks exactly one SES step, with no tracking" do
    smtp = { enabled: true, host: "smtp.example.test", ipv4: "93.184.216.34", port: 587,
      username: SecureRandom.hex(8), password: SecureRandom.hex(20),
      from_address: "sender@example.test", reply_to: "reply@example.test" }
    Rails.application.config.x.smtp_channels = { "workspace_#{@workspace.id}": smtp }
    sender = RelayMill::Senders::SmtpSettings.for_workspace(@workspace.id).activate!(@workspace)
    smtp[:marketing] = @config.slice(:enabled, :postal_address, :public_origin, :dkim_headers_verified, :postal_address_verified)
      .merge(channel_revision: sender.updated_at.utc.iso8601(6), tracking_enabled: true)
    @steps.first.merge!(channel_account_id: sender.id, offset_minutes: 0, email_format: "studio_letter")
    approve
    travel 1.second
    assert record_event(@attempts.first)
    member = entries.sole
    server = travel_back { LocalSmtp.new(smtp) }
    server.run { 2.times { dispatch } }
    assert server.authenticated
    assert server.check_one_click!("marketing") if ENV["RELAYMILL_TEST_SMTP_DKIM"] == "1"
    assert_equal 1, server.connections
    original = member.deliveries.sole
    assert_equal "provider_accepted", original.status
    assert_nil original.delivery_attempt.provider_message_id
    assert_empty original.delivery_attempt.delivery_receipts
    assert_equal 2, member.reload.current_step.position
    mail = Mail.read_from_string(server.message)
    assert_equal [ @readers.first.address ], mail.to
    assert_equal "List-Unsubscribe=One-Click", mail["List-Unsubscribe-Post"].value
    assert_includes mail.text_part.decoded, "Edition one for Alder"
    assert_includes mail.text_part.decoded, @config[:postal_address]
    refute_includes mail.html_part.decoded, "/mail/"
    accept_requests
    travel 60.minutes
    dispatch
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "completed", member.reload.status
    assert_equal [ sender.id, @account.id ], member.deliveries.order(:id).pluck(:channel_account_id)
  end

  test "the only recoverable work before a claim is the original due step" do
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    member = entries.sole
    first_id = member.current_step_id
    assert_nil Sequences::Dispatch.call(member, step_id: first_id)
    assert_empty member.deliveries
    travel 6.minutes
    ApplicationRecord.transaction do
      assert_raises(OutboundCalls::OpenTransaction) { Sequences::Dispatch.call(member, step_id: first_id) }
      assert Sequences::Dispatch.new(member, first_id).claim
      raise ActiveRecord::Rollback
    end
    assert_empty member.reload.deliveries
    accept_requests
    race(2) { dispatch }
    assert_equal 2, member.reload.current_step.position
    travel 1.hour
    assert_nil Sequences::Dispatch.call(member, step_id: first_id)
    assert_requested :post, ENDPOINT, times: 1
    dispatch
    assert_equal "completed", member.reload.status
    assert_requested :post, ENDPOINT, times: 2
  end

  test "lost worker after durable claim holds the original attempt, and source authority cannot be reused" do
    version = approve
    travel 1.minute
    assert record_event(@attempts.first)
    travel 6.minutes
    member = entries.sole
    attempt, = Sequences::Dispatch.new(member, member.current_step_id).claim
    assert_nil attempt.responded_at
    original = attempt.delivery
    assert_nil Broadcasts::SubmitDelivery.call(original)
    assert_nil Sequences::Dispatch.retry_failed(member.source_delivery, attempt_id: member.source_attempt_id, user: @user)
    assert_raises(ActiveRecord::StatementInvalid) do
      Delivery.where(id: original.id).update_all(broadcast_id: member.source_delivery.broadcast_id,
        broadcast_approval_id: member.source_delivery.broadcast_approval_id)
    end
    assert_raises(ActiveRecord::InvalidForeignKey) { Delivery.where(id: original.id).update_all(contact_id: @readers.second.contact_id) }
    assert_raises(ActiveRecord::RecordNotUnique) { original.dup.save! }
    assert_equal version, original.reload.sequence_version
    travel 1.hour
    2.times { dispatch }
    assert_equal "unknown", original.reload.status
    assert_equal attempt, original.delivery_attempts.sole
    assert_not_requested :post, ENDPOINT
    withdraw_first
    assert notice(attempt)
    dispatch
    assert_equal "provider_accepted", original.reload.status
    assert_equal "stopped", member.reload.status
    assert_not_requested :post, ENDPOINT
  end

  test "a studio letter layout change invalidates the enrolled version" do
    @steps.first[:email_format] = "studio_letter"
    version = stub_const(Broadcasts::StudioLetter, :REVISION, Digest::SHA256.hexdigest("previous layout")) do
      approved = approve
      travel 1.minute
      assert record_event(@attempts.first)
      approved
    end
    travel 1.hour
    dispatch
    assert_equal "approval_changed", entries.sole.reason
    RefreshSequenceVersionsJob.perform_now
    assert_equal "superseded", version.reload.status
    assert_not_requested :post, ENDPOINT
  end

  test "an enrollment-only approval from the previous release cannot send on upgrade" do
    version = approve
    travel 1.minute
    assert record_event(@attempts.first)
    preview = version.intent.except("dispatch")
    SequenceVersion.where(id: version.id).update_all(intent: preview, intent_digest: Broadcasts::Intent.digest(preview))
    travel 1.hour
    dispatch
    assert_equal "approval_changed", entries.sole.reason
    RefreshSequenceVersionsJob.perform_now
    assert_equal "superseded", version.reload.status
    assert_equal 1, @sequence.reload.used
    assert_not_requested :post, ENDPOINT
  end

  test "a replaced template and a late receipt cannot transfer work to the new version" do
    start_three
    @steps.first[:email_format] = "studio_letter"
    approve
    confirm_late [ 0, 0, 1 ]
    assert_equal %w[superseded superseded], entries.pluck(:reason)
    assert_equal 2, @sequence.reload.used
  end

  test "changed content blocks submission and changed position cannot bypass a missing predecessor" do
    version = approve
    travel 1.minute
    assert record_event(@attempts.first)
    assert record_event(@attempts.second)
    first, second = entries.to_a
    first.update!(current_step: version.steps.last, due_at: first.occurred_at + 60.minutes)
    travel 1.hour
    assert_nil Sequences::Dispatch.call(first, step_id: first.current_step_id)
    assert_equal "step_mismatch", first.reload.reason
    SequenceStep.where(id: second.current_step_id).update_all(body_markdown: "Changed")
    dispatch
    assert_equal "approval_changed", second.reload.reason
    assert_not_requested :post, ENDPOINT
  end

  test "a restore hold after retry commit reports the recorded attempt and keeps the step waiting" do
    previous = ENV["RELAYMILL_RESTORE_REVIEW"]
    original, path, input = retry_form
    input[:confirm] = "1"
    hold = lambda do |event|
      next unless event.payload[:name] == "DeliveryAttempt Create"
      ActiveRecord.after_all_transactions_commit { ENV["RELAYMILL_RESTORE_REVIEW"] = "1" }
    end
    ActiveSupport::Notifications.subscribed(hold, "sql.active_record") { post path, params: input }
    assert Broadcasts.dispatch_paused?
    assert_response :see_other
    follow_redirect!
    assert_equal "unknown", original.reload.status
    assert_nil original.delivery_attempt.responded_at
    assert_select "[data-state='wait_unknown']", count: 1
    assert_select ".step-attempt", count: 2
    assert_select ".retry-delivery", count: 0
    assert_select "[role=status]", text: /One new attempt recorded/

    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
    post path, params: input
    follow_redirect!
    assert_select "[role=status]", text: /No new attempt/
    travel 1.hour
    dispatch
    assert_counts [ 0, 1, 1 ]
    assert_equal 2, original.delivery_attempts.count
    assert_equal 1, @a.reload.current_step.position
  ensure
    ENV["RELAYMILL_RESTORE_REVIEW"] = previous
  end

  test "only a confirmed attempt in the current workspace has a single scoped retry action" do
    original, path, input = retry_form
    post path, params: input
    assert_response :unprocessable_content
    input[:confirm] = "1"
    @membership.update!(role: "viewer")
    post path, params: input
    assert_response :forbidden
    @membership.update!(role: "editor")
    post retry_delivery_workspace_sequence_path(@workspace, @sequence, @approval, @b, original), params: input
    assert_response :not_found
    post retry_delivery_workspace_sequence_path(@workspace, @sequence, @other_approval, @a, original), params: input
    assert_response :not_found
    assert_counts [ 0, 0, 0 ]
    accept_requests
    2.times do
      post path, params: input
      assert_response :see_other
      follow_redirect!
      assert_select ".retry-delivery", count: 0
      assert_select ".step-attempt", count: 2
    end
    assert_equal @user.id, original.reload.delivery_attempt.authorized_by_id
    travel 1.hour
    dispatch
    assert_counts [ 1, 1, 1 ], first: [ 2, 1, 1 ]
  end

  test "an earlier topic opt out, changed sender or lost authority blocks retries" do
    start_three(response: :reject)
    first = @a.deliveries.sole
    initial = first.delivery_attempt
    @a.change!(@user, "pause")
    assert_nil retry_step(first, initial)
    @a.change!(@user, "resume")
    withdraw_first
    assert_nil retry_step(first, initial)
    @account.update!(from_address: "new@example.test")
    assert_nil retry_step(first, initial)
    travel 1.hour
    dispatch
    assert_counts [ 0, 0, 0 ]
    assert_equal "failed", first.reload.status
  end

  test "SDK send and receipt can race without duplicating a step or creating a second trigger" do
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    travel 5.minutes
    entry = entries.sole
    stub_request(:post, ENDPOINT).to_return do |request|
      delivery = entry.deliveries.sole
      assert_equal "unknown", delivery.status
      payload = JSON.parse(request.body)
      attempt = delivery.delivery_attempt
      assert_equal attempt.reference, payload.fetch("EmailTags").sole["Value"]
      assert notice(attempt, type: "Delivery", message_id: "early")
      assert_nil attempt.reload.responded_at
      assert_equal 2, entry.reload.current_step.position
      { body: { MessageId: "early" }.to_json }
    end
    dispatch
    dispatch
    assert_requested :post, ENDPOINT, times: 1
    assert_equal "delivered", entry.deliveries.sole.status
    assert_equal 1, entries.count
    assert_equal "provider_accepted", entry.deliveries.sole.delivery_attempt.outcome
    assert_equal "running", entry.reload.status
  end

  test "signed acceptance resolves the matching unknown via HTTP with no new enrollment" do
    @steps.first[:offset_minutes] = 0
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    stub_request(:post, ENDPOINT).to_timeout
    dispatch
    @settings = @config
    @identity = @readers.first
    entry = entries.sole
    @attempt = entry.deliveries.sole.delivery_attempt
    with_certificate do
      post_notification(receipt("Send")) { |body| body["Signature"] = "bad" }
      assert_response :forbidden
      mismatch = receipt("Send")
      mismatch["mail"]["tags"]["relaymill_attempt"] = [ SecureRandom.uuid ]
      post_notification(mismatch)
      assert_response :unprocessable_content
      assert_equal "unknown", @attempt.delivery.reload.status
      assert_equal 1, entry.reload.current_step.position
      2.times { post_notification(receipt("Send"), id: "verified") }
      assert_response :no_content
      assert_equal "provider_accepted", @attempt.delivery.reload.status
      assert_equal 2, entry.reload.current_step.position
      assert_equal 1, @attempt.delivery_receipts.count
      post_notification(receipt("Delivery"))
      assert_response :no_content
      assert_equal "delivered", @attempt.delivery.reload.status
      assert_equal 1, entries.count
      post_notification(receipt("Complaint"))
      assert_response :no_content
      post_notification(receipt("Delivery"))
      assert_equal "complained", @attempt.delivery.reload.status
      assert_equal "stopped", entry.reload.status
    end
    travel 1.hour
    dispatch
    assert_requested :post, ENDPOINT, times: 1
  end

  test "delivery migration preserves existing evidence and cannot discard attempted steps" do
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    migration = IdentifySequenceDeliveries.new
    original = entries.sole.source_attempt
    ApplicationRecord.connection_pool.with_connection do |connection|
      migration.suppress_messages do
        migration.exec_migration(connection, :down)
        assert_not_includes connection.columns("deliveries").map(&:name), "sequence_step_id"
        migration.exec_migration(connection, :up)
        assert_empty connection.exec_query("PRAGMA foreign_key_check").rows
        assert_equal original.id, entries.sole.source_attempt.id
        assert_equal "delivered", original.delivery.reload.status
        travel 5.minutes
        accept_requests
        dispatch
        assert_raises(ActiveRecord::IrreversibleMigration) { migration.exec_migration(connection, :down) }
        assert_equal "provider_accepted", entries.sole.deliveries.sole.status
      end
    end
  end

  test "the paused guide finds a stopped sequence until the late receipt settles its email" do
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    start_three
    withdraw_first
    assert_equal "stopped", @a.reload.status
    delivery = @a.deliveries.sole
    view_guide_as_reader
    get workspace_guide_path(@workspace)
    assert_select "#sequence-deliveries", count: 0
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    target = review_workspace_sequence_path(@workspace, @sequence, @approval, before: @a.id + 1,
      anchor: "sequence-delivery-#{delivery.id}")
    assert_no_difference [ "Delivery.count", "DeliveryAttempt.count", "SolidQueue::Job.count" ] do
      get workspace_guide_path(@workspace)
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "#scheduled-broadcasts strong", text: /no approved email broadcasts/
      assert_select "#started-broadcasts", count: 0
      assert_select "#sequence-deliveries li", count: 1
      assert_select "#sequence-deliveries a[href=?]", target, text: /Step 1.*unconfirmed/i
      assert_select "#sequence-deliveries li", text: /Stopped/
      assert_select "main form, main button", count: 0
      assert_select "textarea", text: /Delivery #|Sequence #/, count: 0
      assert_no_match(/example\.test|Alder|Primary 1|#{delivery.delivery_attempt.reference}/i, response.body)
      get target.split("#").first
      assert_response :success
      assert_select "#entry-#{@a.id} #sequence-delivery-#{delivery.id}[data-state=unknown] details", count: 1
      assert_select ".retry-delivery, .review-actions button", count: 0
    end
    assert notice(delivery.delivery_attempt)
    assert_equal "provider_accepted", delivery.reload.status
    assert_equal "unknown", delivery.delivery_attempt.outcome
    get workspace_guide_path(@workspace)
    assert_select "#sequence-deliveries", count: 0
    assert_equal "stopped", @a.reload.status
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
  end

  test "the paused guide pages sequence claims independently and respects the selected workspace" do
    pause = ENV["RELAYMILL_PAUSE_DISPATCH"]
    start_three
    10.times do
      series = @workspace.sequences.create!(name: "Other sequence")
      version = SequenceVersion.submit!(series, @user, attributes: @fields, steps: @steps)
      assert_equal :ok, version.decide!(@user, "approved")
      step = version.steps.first
      member = @a.dup
      member.update!(sequence: series, sequence_version: version, current_step: step)
      member.deliveries.create!(workspace_id: @workspace.id, contact_id: member.contact_id, channel_account_id: @account.id,
        channel_identity_id: member.channel_identity_id, address_version: member.address_version, sequence_version: version,
        sequence_step: step, status: "claiming", marketing: true, channel_type: "email")
    end
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
    view_guide_as_reader
    guide = workspace_guide_path(@workspace)
    get guide, params: { locale: "zh-CN", before: 8, deliveries_before: 9 }
    assert_select "#sequence-deliveries li", count: 10, text: /正在认领/
    get css_select("#sequence-deliveries a[rel=next]").sole["href"]
    assert_select "#sequence-deliveries li", count: 1, text: /受理待核/
    assert_select "#sequence-deliveries p", text: /不要重发/
    get css_select("header a[lang=en]").sole["href"]
    assert_select "#sequence-deliveries li", count: 1, text: /unconfirmed/
    latest = css_select("#sequence-deliveries > a").sole["href"]
    assert_equal({ "before" => "8", "deliveries_before" => "9", "locale" => "en" }, Rack::Utils.parse_query(URI(latest).query))
    get latest
    assert_select "#sequence-deliveries li", count: 10
    %w[0 -1 invalid 9223372036854775808].each do |value|
      get guide, params: { steps_before: value }
      assert_response :bad_request
    end
    @other = Workspace.create!(name: "Other")
    @other.memberships.create!(user: @user, role: "viewer")
    get root_path
    post select_workspace_path(@other), params: { authenticity_token: css_select('meta[name="csrf-token"]').sole["content"] }
    assert_response :see_other
    get guide
    assert_response :success
    assert_select "form[action=?]", workspace_switch_path
    assert_select "#sequence-deliveries", count: 0
    get workspace_guide_path(@other)
    assert_response :success
    assert_select "#sequence-deliveries", count: 0
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = pause
  end

  private

  def view_guide_as_reader
    @membership.update!(role: "viewer", approver: false)
    get new_session_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
  end

  def withdraw_first
    token = TopicUnsubscribe.issue(@readers.first, topic: "welcome")
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(token), token: token)
  end

  def retry_step(delivery, attempt)
    Sequences::Dispatch.retry_failed(delivery, attempt_id: attempt.id, user: @user)
  end

  def confirm_late(expected, wait: true)
    original = @a.deliveries.sole
    attempt = original.delivery_attempt
    assert notice(attempt)
    assert_equal "provider_accepted", original.reload.status
    travel_to @event_time + 60.minutes if wait
    2.times { dispatch }
    assert notice(attempt, id: "repeat")
    dispatch
    assert_counts expected
    assert_equal 1, original.delivery_attempts.count
  end

  # A retained SDK exception, with no HTTP request and no operator input.
  def refusal(attempt, address: @readers.first.address, status: 400, reference: attempt.reference,
    set: "studio", source: @account.from_address)
    context = Seahorse::Client::RequestContext.new(operation_name: :send_email,
      config: Struct.new(:region).new(@account.region),
      params: { email_tags: [ { name: "relaymill_attempt", value: reference } ],
        destination: { to_addresses: [ address ] }, from_email_address: source, configuration_set_name: set })
    context.http_response.status_code = status
    context.http_response.headers["x-amzn-requestid"] = SecureRandom.uuid
    Aws::SESV2::Errors::MessageRejected.new(context, "Synthetic")
  end

  def retry_form
    start_three(response: :reject)
    original = @a.deliveries.sole
    get new_session_path
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
    get review_workspace_sequence_path(@workspace, @sequence, @approval)
    assert_response :success
    assert_select ".retry-delivery", count: 1
    assert_select "[data-state='wait_failed']", count: 1
    token = css_select('meta[name="csrf-token"]').sole["content"]
    input = { authenticity_token: token, attempt_id: original.delivery_attempt.id }
    path = retry_delivery_workspace_sequence_path(@workspace, @sequence, @approval, @a, original)
    [ original, path, input ]
  end

  def dispatch
    DispatchSequenceStepsJob.perform_now
  end

  def start_three(expiry: nil, deadline: 120, response: :timeout)
    @destinations = @readers.map(&:address)
    @steps[0][:subject] = "Primary 1"
    @steps[1].merge!(subject: "Primary 2", expires_minutes: deadline)
    @approval = expiry ? approve(until_revoked: false, ends_at: expiry) : approve
    secondary = @workspace.sequences.create!(name: "Independent")
    steps = @steps.map.with_index { |step, i| step.merge(subject: "Secondary #{i + 1}", topic: "news", expires_minutes: nil) }
    @other_approval = SequenceVersion.submit!(secondary, @user, attributes: @fields.merge(source_topic: "welcome"), steps: steps)
    assert_equal :ok, @other_approval.decide!(@user, "approved")
    third_source = broadcast_to([ @readers.first ], topic: "welcome").sole
    travel 1.minute
    @event_time = Time.current
    @attempts.first(2).each { |item| assert record_event(item) }
    assert record_event(third_source)
    @a, @b = entries.to_a
    @c = secondary.enrollments.sole
    assert_equal @a.contact_id, @c.contact_id
    accept_requests
    target = stub_request(:post, ENDPOINT).with { |req| sent_to?(req, "Primary 1", @readers.first.address) }
    if response == :timeout
      target.to_timeout
    elsif response == :reject
      target.to_return_json(status: 400, headers: { "x-amzn-errortype" => "MessageRejected" }, body: { message: "Rejected" })
    end
    travel 5.minutes
    race(2) { dispatch }
    assert_counts [ 0, 0, 0 ]
    assert_equal [ 1, 2, 2 ], [ @a, @b, @c ].map { |entry| entry.reload.current_step.position }
    assert_equal response == :reject ? "failed" : "unknown", @a.deliveries.sole.status
  end

  def accept_requests
    stub_request(:post, ENDPOINT).to_return { { body: { MessageId: SecureRandom.uuid }.to_json } }
  end

  def sent_to?(request, subject, address)
    data = JSON.parse(request.body)
    data.dig("Content", "Simple", "Subject", "Data") == subject && data.dig("Destination", "ToAddresses") == [ address ]
  end

  def assert_counts(second, first: [ 1, 1, 1 ])
    [ [ "Primary", 0 ], [ "Primary", 1 ], [ "Secondary", 0 ] ].each_with_index do |(name, reader), i|
      [ first[i], second[i] ].each_with_index do |count, j|
        assert_requested(:post, ENDPOINT, times: count) { |req| sent_to?(req, "#{name} #{j + 1}", @destinations[reader]) }
      end
    end
  end

  def notice(attempt, reference: attempt.reference, address: @readers.first.address, topic: attempt.topic_arn,
    type: "Send", id: "accept-a", account: @account, message_id: "accepted-by-provider")
    event = { "eventType" => type, "mail" => { "sendingAccountId" => "123456789012", "source" => @account.from_address,
      "destination" => [ address ], "messageId" => message_id, "tags" => { "relaymill_attempt" => [ reference ] } },
      "delivery" => { "recipients" => [ address ], "timestamp" => Time.current.utc.iso8601(6) } }
    Ses::Receipt.new(account, topic, id, event).record
  end
end
