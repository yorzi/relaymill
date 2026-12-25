require_relative "../config/environment"
require "rails/test_help"

class BroadcastApprovalTest < ActiveSupport::TestCase
  setup do
    @workspace = Workspace.create!(name: "Example studio")
    @author = User.create!(email_address: "author@example.test", password: SecureRandom.hex(16))
    @member = @workspace.memberships.create!(user: @author, role: "editor")
    @reviewer = User.create!(email_address: "reviewer@example.test", password: SecureRandom.hex(16))
    @review_member = @workspace.memberships.create!(user: @reviewer, role: "viewer", approver: true)
    @segment = @workspace.segments.create!(name: "English readers", predicate: { "op" => "AND",
      "rules" => [ { "field" => "contacts.locale", "operator" => "eq", "value" => "en" } ] })
    @sender = @workspace.configure_ses!(region: "eu-west-1", from_address: "news@example.test",
      access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
    @draft = @workspace.broadcasts.create!(name: "Studio updates", topic: "updates", channel_type: "email",
      subject: "Winter notes", body_markdown: "A synthetic message.", segment: @segment, channel_account: @sender)
    @first = add_reader("alder")
  end

  test "identical submissions reuse the frozen numeric order and only a current approver may decide" do
    second = add_reader("birch")
    approval = submit
    assert_equal [ @first, second ].sort_by(&:contact_id).map { |i| [ i.contact_id.to_s, i.id.to_s, "1" ] }, approval.snapshot
    assert_equal approval, submit
    assert_match(/\A[0-9a-f]{64}\z/, approval.intent_digest)
    assert_raises(BroadcastApproval::Forbidden) { approval.decide!(@author, "approved") }
    assert_equal :ok, approval.decide!(@reviewer, "approved")
    assert_equal @reviewer, approval.reload.decided_by
    @review_member.update!(approver: false)
    assert_raises(BroadcastApproval::Forbidden) { approval.decide!(@reviewer, "approved") }
    @member.destroy!
    assert_raises(BroadcastApproval::Forbidden) { submit }
  end

  test "equal-size replacement conflicts on the old decision and requires a new fingerprint" do
    old = submit
    @first.contact.update!(locale: "zh-CN")
    replacement = add_reader("birch")
    assert_equal :conflict, old.decide!(@reviewer, "approved")
    assert_equal "superseded", old.reload.status
    current = submit
    assert_equal old.snapshot.length, current.snapshot.length
    refute_equal old.intent_digest, current.intent_digest
    assert_equal replacement.id.to_s, current.snapshot.sole[1]
    assert_equal :ok, current.decide!(@reviewer, "rejected")
  end

  test "edits to submitted details invalidate an approval and retain its original message" do
    old = submit
    assert_equal :ok, old.decide!(@reviewer, "approved")
    @draft.update!(body_markdown: "Another synthetic message.")
    assert_equal "superseded", old.reload.status
    assert_equal "A synthetic message.", old.intent.fetch("body_markdown")
    second = submit
    @sender.update!(from_address: "other@example.test")
    assert_equal "superseded", second.reload.status
    third = submit
    @segment.update!(predicate: { op: "OR", rules: [ { field: "contacts.locale", operator: "eq", value: "en" } ] })
    assert_equal "superseded", third.reload.status
  end

  test "a withdrawn explicit identity never falls back and eligibility loss preserves the original scope" do
    alternate = @first.contact.build_identity(channel_type: "email", address: "second@example.test")
    @first.contact.save!
    grant(alternate)
    assert_equal @first.id.to_s, submit.snapshot.sole[1]
    @draft.add_recipient!(contact_id: @first.contact_id, identity_id: alternate.id)
    request = submit
    assert_equal alternate.id.to_s, request.snapshot.sole[1]
    token = TopicUnsubscribe.issue(alternate, topic: "updates")
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(token))
    assert_equal :ok, request.decide!(@reviewer, "approved")
    assert_equal :unsubscribed, alternate.reload.recipient_status(topic: "updates", version: request.snapshot.sole.last.to_i)
    assert_raises(Broadcast::InvalidRecipient) { submit }
    assert_equal "approved", request.reload.status
    refute_equal @first.id.to_s, request.snapshot.sole[1]
  end

  test "global suppression blocks selection and an empty segment cannot be submitted" do
    AddressSuppression.for_identity(@first).create!(reason: "manual")
    assert_raises(Broadcast::InvalidRecipient) { submit }
    @first.contact.update!(locale: "zh-CN")
    assert_raises(Broadcast::InvalidRecipient) { submit }
    assert_equal 0, BroadcastApproval.count
  end

  test "post-approval checks exclude a withdrawn identity and revocation preserves the original decision" do
    second = add_reader("birch")
    approval = submit
    approval.decide!(@reviewer, "approved")
    original = approval.snapshot.deep_dup
    assert_equal [ :permission_recorded, :permission_recorded ], approval.check_frozen_recipients!.pluck(:status)
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@first, topic: "updates")))
    checks = approval.check_frozen_recipients!
    assert_equal [ [ @first.id.to_s, :unsubscribed ], [ second.id.to_s, :permission_recorded ] ], checks.pluck(:identity_id, :status)
    assert_equal original, approval.reload.snapshot
    assert_raises(BroadcastApproval::Forbidden) { approval.revoke!(@author) }
    assert_equal :ok, approval.revoke!(@reviewer)
    time = approval.reload.revoked_at
    assert_equal :ok, approval.revoke!(@reviewer)
    assert_equal time, approval.reload.revoked_at
    assert_equal @reviewer, approval.revoked_by
    assert_equal @reviewer, approval.decided_by
    assert_nil approval.check_frozen_recipients!
  end

  test "a previously approved segment cannot pass review after same-count replacement" do
    approval = submit
    approval.decide!(@reviewer, "approved")
    @first.contact.update!(locale: "zh-CN")
    add_reader("cedar")
    assert_nil approval.check_frozen_recipients!
    assert_equal "superseded", approval.reload.status
  end

  test "canonical hashing preserves array order, normalizes object keys, and refuses lossy integer predicates" do
    assert_equal Broadcasts::Intent.digest({ x: 1, y: 2 }), Broadcasts::Intent.digest({ y: 2, x: 1 })
    refute_equal Broadcasts::Intent.digest([ "2", "10" ]), Broadcasts::Intent.digest([ "10", "2" ])
    assert_raises(BroadcastApproval::InvalidSubmission) { Broadcasts::Intent.digest({ "rules" => [ 2**53 + 1 ] }) }
  end

  test "preview of a started segment cannot add later matches or keep a changed personalized input" do
    second = add_reader("birch")
    @draft.update!(subject: "Hello {{ contact.name }}", scheduled_at: 1.minute.ago)
    approval = submit
    assert_equal :ok, approval.decide!(@reviewer, "approved")
    schedule = Broadcasts::Schedule.new(approval)
    assert_equal :ok, schedule.register!(@author)
    schedule.start_if_due!(Time.current)
    assert_equal "sending", approval.reload.schedule_state
    add_reader("later")
    second.contact.update!(name: "Changed")
    assert_no_difference %w[Delivery.count BroadcastRecipient.count BroadcastApproval.count] do
      assert_equal [ @first.id ], Broadcasts::Audience.new(@draft).preview_identity_ids
    end
    assert_equal :ok, approval.revoke!(@reviewer)
    assert_empty Broadcasts::Audience.new(@draft).preview_identity_ids
  end

  test "scheduling and the due worker enforce both consent gates and permanently pin the claimed scope" do
    second = add_reader("birch")
    third = add_reader("cedar")
    @draft.update!(scheduled_at: 1.hour.from_now)
    approval = submit
    schedule = Broadcasts::Schedule.new(approval)
    assert_equal :conflict, schedule.register!(@author)
    approval.decide!(@reviewer, "approved")
    assert_raises(BroadcastApproval::Forbidden) { schedule.register!(@reviewer) }
    AddressSuppression.for_identity(@first).create!(reason: "complaint")
    2.times { assert_equal :ok, schedule.register!(@author) }
    first_row = Delivery.sole
    assert_equal [ @first.id, "suppressed", "suppressed" ], [ first_row.channel_identity_id, first_row.status, first_row.suppression_reason ]
    assert_equal "scheduled", @draft.status
    assert_equal @author.id, approval.reload.scheduled_by_id
    DispatchScheduledBroadcastsJob.perform_now
    assert_equal "scheduled", approval.reload.schedule_state
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(second, topic: "updates")))
    travel_to(@draft.scheduled_at + 1.second) { 2.times { DispatchScheduledBroadcastsJob.perform_now } }
    assert_equal "sending", approval.reload.schedule_state
    assert_equal [ [ @first.id, "suppressed", "suppressed" ], [ second.id, "suppressed", "unsubscribed" ],
      [ third.id, "claiming", nil ] ], Delivery.order(:contact_id).pluck(:channel_identity_id, :status, :suppression_reason)
    assert_equal first_row.updated_at, first_row.reload.updated_at
    assert_equal [ approval.id ], Delivery.distinct.pluck(:broadcast_approval_id)
    refute @draft.update(subject: "Changed after claim")
    @draft.reload
    assert_raises(Broadcast::InvalidRecipient) { @draft.add_recipient!(contact_id: third.contact_id, identity_id: third.id) }
    approval.revoke!(@reviewer)
    assert_raises(BroadcastApproval::InvalidSubmission) { submit }
    assert_equal "sending", @draft.status
  end

  test "a revoked schedule or a replacement segment member cannot start delivery preparation" do
    @draft.update!(scheduled_at: 1.minute.ago)
    first = submit
    first.decide!(@reviewer, "approved")
    Broadcasts::Schedule.new(first).register!(@author)
    first.revoke!(@reviewer)
    DispatchScheduledBroadcastsJob.perform_now
    assert_empty Delivery.all
    replacement = submit
    replacement.decide!(@reviewer, "approved")
    DispatchScheduledBroadcastsJob.perform_now
    assert_nil replacement.reload.schedule_state
    Broadcasts::Schedule.new(replacement).register!(@author)
    @first.contact.update!(locale: "zh-CN")
    add_reader("birch")
    DispatchScheduledBroadcastsJob.perform_now
    assert_equal "superseded", replacement.reload.status
    assert_equal "draft", @draft.status
    assert_empty Delivery.all
  end

  %w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].each do |flag|
    test "a hold during a due audience check preserves the schedule under #{flag}" do
      previous = ENV[flag]
      second = add_reader("birch")
      @draft.update!(scheduled_at: 1.minute.ago)
      approval = submit
      assert_equal :ok, approval.decide!(@reviewer, "approved")
      assert_equal :ok, Broadcasts::Schedule.new(approval).register!(@author)
      refute Broadcasts.dispatch_paused?

      # Set the hold during the real permission lookup, after the job and
      # the individual schedule have both passed their entry checks.
      hold = ->(event) { ENV[flag] = "1" if event.payload[:name] == "MarketingPermission Pluck" }
      ActiveSupport::Notifications.subscribed(hold, "sql.active_record") do
        DispatchScheduledBroadcastsJob.perform_now
      end
      assert Broadcasts.dispatch_paused?
      assert_equal "scheduled", approval.reload.schedule_state
      assert_empty Delivery.all

      TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@first, topic: "updates")))
      ENV[flag] = previous
      2.times { DispatchScheduledBroadcastsJob.perform_now }
      assert_equal "sending", approval.reload.schedule_state
      assert_equal [ [ @first.id, "suppressed", "unsubscribed" ], [ second.id, "claiming", nil ] ],
        Delivery.order(:contact_id).pluck(:channel_identity_id, :status, :suppression_reason)
    ensure
      ENV[flag] = previous
    end
  end

  test "a failed claim rolls back the schedule transition and a later worker can complete it" do
    @draft.update!(scheduled_at: 1.minute.ago)
    approval = submit
    approval.decide!(@reviewer, "approved")
    Broadcasts::Schedule.new(approval).register!(@author)

    ApplicationRecord.with_connection do |db|
      db.execute("CREATE TEMP TRIGGER fail_claim BEFORE INSERT ON deliveries BEGIN SELECT RAISE(ABORT, 'interrupted'); END")
      begin
        error = assert_raises(ActiveRecord::StatementInvalid) { DispatchScheduledBroadcastsJob.perform_now }
        assert_match(/interrupted/, error.message)
        assert_equal "scheduled", approval.reload.schedule_state
        assert_empty Delivery.all
      ensure
        db.execute("DROP TRIGGER fail_claim")
      end
    end

    DispatchScheduledBroadcastsJob.perform_now
    assert_equal "sending", approval.reload.schedule_state
    assert_equal "claiming", Delivery.sole.status
  end

  test "an unscheduled approval stays out of the due scan" do
    approval = submit
    approval.decide!(@reviewer, "approved")
    assert_equal :conflict, Broadcasts::Schedule.new(approval).register!(@author)
    assert_nil approval.reload.schedule_state
    assert_empty BroadcastApproval.due(Time.current)
  end

  test "a referenced name change requires a new approval while a withdrawal preserves the frozen inputs" do
    @draft.update!(subject: "Notes for {{ contact.name }}", body_markdown: "Inbox: {{ contact.email }}")
    first = submit
    refute_equal Broadcasts::Intent.digest({}), first.intent.fetch("rendered_inputs_digest")
    @first.contact.update!(name: "Updated name")
    assert_equal :conflict, first.decide!(@reviewer, "approved")
    second = submit
    refute_equal first.intent_digest, second.intent_digest
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@first, topic: "updates")))
    @first.contact.update!(name: "No longer receiving")
    assert_equal :ok, second.decide!(@reviewer, "approved")
    assert_equal :unsubscribed, second.check_frozen_recipients!.sole.fetch(:status)
  end

  test "malformed variables fail save and missing recipient inputs block submission" do
    refute @draft.update(body_markdown: "Hello {{ contact.name")
    assert @draft.errors[:body_markdown].present?
    refute @draft.update(body_markdown: "{{ contact.private_value }}")
    @draft.update!(body_markdown: "{{ contact.name }}")
    @first.contact.update!(name: nil)
    assert_raises(BroadcastApproval::InvalidSubmission) { submit }
  end

  test "a studio letter without a body keeps its HTML preview while the draft is incomplete" do
    @draft.update!(email_format: "studio_letter", body_markdown: nil)
    message = Broadcasts::EmailMessage.render(@draft, @first)
    assert_predicate message.html, :present?
    assert_equal :missing_text, message.content_error
    assert_raises(BroadcastApproval::InvalidSubmission) { submit }
  end

  test "a shared subject never reuses a personalized studio letter for the next reader" do
    second = add_reader("birch")
    @draft.update!(email_format: "studio_letter", body_markdown: "## For {{ contact.name }}")
    snapshot = Broadcasts::Audience.new(@draft).snapshot
    messages = []
    inputs = Broadcasts::Intent.input_digests(@draft, snapshot) { |message| messages << message }
    assert_equal [ @first, second ].map { |reader| Broadcasts::EmailMessage.render(@draft, reader) }, messages
    assert_includes messages.last.text, "birch"
    assert_includes messages.last.html, "birch"
    assert_equal submit.recipient_input_digests, inputs
  end

  test "personalized letters inline styles once per review and match separate renders for every reader" do
    readers = [ @first, add_reader("birch"), add_reader("cedar"), add_reader("maple") ]
    readers[0].contact.update!(name: "你好 <img src=x> & 🥕")
    readers[1].contact.update!(name: "Tree " * 40)
    readers[2].contact.update!(name: "https://example.test/")
    @draft.update!(email_format: "studio_letter", subject: "For {{ contact.name }}", body_markdown: <<~BODY)
      ## {{ contact.name }}

      - **{{ contact.locale }}** {{ contact.email }}
      - [{{ contact.name }}](https://example.test/)
      - [Fixed](https://example.test/{{ contact.name }})

      RMLabc {{ contact.name }}
    BODY
    snapshot = Broadcasts::Audience.new(@draft).snapshot
    2.times do
      expected = readers.map { |reader| Broadcasts::EmailMessage.render(@draft, reader) }
      actual = []
      inlines = 0
      trace = TracePoint.new(:call) do |frame|
        inlines += 1 if frame.method_id == :to_inline_css && frame.self.is_a?(Premailer)
      end
      trace.enable(target_thread: Thread.current) do
        Broadcasts::Intent.input_digests(@draft, snapshot) { |message| actual << message }
      end
      assert_equal expected, actual
      assert_equal 1, inlines
      refute_includes actual.first.html, "<img src=x>"
      assert_equal [ "https://example.test/" ], Nokogiri::HTML5(actual.last.html).css("a[href]").map { |a| a["href"] }
      refute_includes actual.last.text, "你好"
      readers.last.contact.update!(name: "更新")
    end
  end

  test "an invisible field cannot add a destination or hide missing input in a later reader" do
    other = add_reader("birch")
    @draft.update!(email_format: "studio_letter", body_markdown: "[Read](https://example.test/{{ contact.name }})")
    snapshot = Broadcasts::Audience.new(@draft).snapshot
    messages = []
    Broadcasts::Intent.input_digests(@draft, snapshot) { |message| messages << message }
    assert_equal [ @first, other ].map { |reader| Broadcasts::EmailMessage.render(@draft, reader) }, messages
    messages.each { |message| assert_empty Nokogiri::HTML5(message.html).css("a[href]") }
    other.contact.update!(name: nil)
    assert_raises(BroadcastApproval::InvalidSubmission) { submit }
    assert_empty @draft.broadcast_approvals
  end

  test "a control character in a later body uses the independent rendering and leaves the next reader intact" do
    readers = [ @first, add_reader("birch"), add_reader("cedar") ]
    readers[1].contact.update!(name: "Birch\r\nTree")
    @draft.update!(email_format: "studio_letter", body_markdown: "## Hi {{ contact.name }}")
    snapshot = Broadcasts::Audience.new(@draft).snapshot
    messages = []
    Broadcasts::Intent.input_digests(@draft, snapshot) { |message| messages << message }
    assert_equal readers.map { |reader| Broadcasts::EmailMessage.render(@draft, reader) }, messages
    assert_equal 3, submit.snapshot.length
  end

  test "a fixed subject with a tab stays editable and a corrected draft retains its original digest format" do
    @draft.update!(subject: "Winter\tnotes")
    assert_raises(BroadcastApproval::InvalidSubmission) { submit }
    assert_empty @draft.broadcast_approvals
    @draft.update!(subject: "Winter notes")
    approval = submit
    assert_equal({}, approval.recipient_input_digests)
    assert_equal Broadcasts::Intent.digest({}), approval.intent.fetch("rendered_inputs_digest")
    assert_predicate approval, :matches_draft?
  end

  test "a later reader can invalidate the rendered subject without replacing a pending review" do
    second = add_reader("birch")
    @draft.update!(subject: "Notes for {{ contact.name }}", email_format: "studio_letter")
    original = submit
    second.contact.update!(name: "Birch\tTree")
    assert_no_difference [ "BroadcastApproval.count", "Delivery.count", "DeliveryAttempt.count" ] do
      error = assert_raises(BroadcastApproval::InvalidSubmission) { submit }
      assert_equal "A subject is empty or contains control characters. Check the subject and any contact fields it uses before submitting again.", error.message
    end
    assert_equal "pending", original.reload.status
    refute original.matches_draft?
    refute_predicate @draft.reload, :started?

    second.contact.update!(name: "Birch Tree")
    replacement = submit
    refute_equal original.intent_digest, replacement.intent_digest
    assert_equal "superseded", original.reload.status
    assert_equal 2, replacement.snapshot.size
  end

  test "a full check of unchanged inputs reads only the referenced columns and no address" do
    second = add_reader("birch")
    snapshot = Broadcasts::Audience.new(@draft).snapshot
    [ %w[email], %w[name], %w[locale], %w[locale email name] ].each do |fields|
      @draft.update!(subject: fields.map { |field| "{{ contact.#{field} }}" }.join(" "))
      rendered = []
      inputs = Broadcasts::Intent.input_digests(@draft, snapshot) { |message| rendered << message }
      assert_equal [ @first, second ].map { |reader| Broadcasts::EmailMessage.render(@draft, reader) }, rendered

      projections = []
      capture = ->(event) do
        sql = event.payload[:sql]
        projections << sql.split(" FROM ").first if event.payload[:name] != "SCHEMA" && sql.start_with?("SELECT")
      end
      [ nil, inputs ].each do |previous|
        projections.clear
        ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
          assert_equal inputs, Broadcasts::Intent.input_digests(@draft, snapshot, previous: previous)
        end
        assert_equal 1, projections.size
        columns = projections.sole.scan(/"([a-z_]+)"\."([a-z_]+)"/).map(&:last)
        assert_equal (%w[contact_id id] + fields.map { |key| key == "email" ? "address_digest" : key }).sort, columns.sort
      end
    end
  end

  test "a fresh review cannot retain a withdrawn reader’s previous input" do
    other = add_reader("birch")
    @draft.update!(body_markdown: "{{ contact.name }} at {{ contact.email }}", email_format: "studio_letter")
    approval = submit
    snapshot = approval.snapshot
    original = approval.recipient_input_digests
    other.update!(subscribed: false)
    other.contact.update!(name: "Updated")
    current = Broadcasts::Intent.input_digests(@draft, snapshot)
    assert_equal original.fetch(@first.contact_id.to_s), current.fetch(@first.contact_id.to_s)
    assert_equal Broadcasts::Intent.digest("name" => "Updated", "email_digest" => other.address_digest),
      current.fetch(other.contact_id.to_s)
    refute_equal original, current
    assert_equal original, Broadcasts::Intent.input_digests(@draft, snapshot, previous: original)

    other.contact.update!(name: nil)
    assert_raises(Broadcasts::ContactText::Invalid) { Broadcasts::Intent.input_digests(@draft, snapshot) }
    assert_equal original, Broadcasts::Intent.input_digests(@draft, snapshot, previous: original)
  end

  test "a blocked reader cannot mask a second changed input in the same batch" do
    second = add_reader("birch")
    @draft.update!(body_markdown: "{{ contact.email }} {{ contact.name }}")
    approval = submit
    @first.update!(subscribed: false)
    @first.contact.update!(name: nil)
    assert_predicate approval, :matches_draft?
    second.contact.update!(name: "Birch Tree")
    refute_predicate approval, :matches_draft?
    assert_equal :conflict, approval.decide!(@reviewer, "approved")
    assert_empty @draft.deliveries
  end

  test "input checks cover the next slice and preserve the exact contact and identity pair" do
    @draft.update!(subject: "Hi {{ contact.name }}", body_markdown: "{{ contact.locale }} {{ contact.email }}")
    readers = [ @first ] + Array.new(500) { |index| add_reader("sample#{index}") }
    snapshot = readers.map { |identity| [ identity.contact_id.to_s, identity.id.to_s, "1" ] }
    messages = []
    inputs = Broadcasts::Intent.input_digests(@draft, snapshot) { |message| messages << [ message.subject, message.text ] }
    assert_equal readers.map { |reader| [ "Hi #{reader.contact.name}", "en #{reader.address}" ] }, messages
    assert_equal 501, inputs.size
    last = readers.last
    expected = Broadcasts::Intent.digest("name" => "sample499", "locale" => "en", "email_digest" => last.address_digest)
    assert_equal expected, inputs.fetch(last.contact_id.to_s)
    mismatched = [ [ @first.contact_id.to_s, last.id.to_s, "1" ] ]
    assert_raises(Broadcasts::ContactText::Invalid) { Broadcasts::Intent.input_digests(@draft, mismatched) }

    assert_equal inputs, Broadcasts::Intent.input_digests(@draft, snapshot, previous: inputs)
    last.contact.update!(locale: "zh-CN")
    changed = Broadcasts::Intent.input_digests(@draft, snapshot, previous: inputs)
    assert_equal changed, Broadcasts::Intent.input_digests(@draft, snapshot)
    assert_equal inputs.keys, changed.keys
    assert_equal [ last.contact_id.to_s ], inputs.keys.select { |id| inputs[id] != changed[id] }
    last.contact.update!(name: nil)
    assert_raises(Broadcasts::ContactText::Invalid) { Broadcasts::Intent.input_digests(@draft, snapshot, previous: inputs) }
    last.update!(subscribed: false)
    assert_equal inputs, Broadcasts::Intent.input_digests(@draft, snapshot, previous: inputs)
  end

  test "segment review and submission batch the same 501 members, rechecking the last address after preview" do
    # Span two batches with the same rules an operator can save.
    rules = { op: "AND", rules: [
      { field: "contacts.locale", operator: "eq", value: "en" },
      { field: "channel.email.active", operator: "eq", value: true },
      { op: "OR", rules: [ { field: "custom.plan", operator: "eq", value: "team" },
        { field: "custom.plan", operator: "eq", value: "pro" } ] }
    ] }
    @segment.update!(predicate: rules)
    @first.contact.update!(custom_attributes: { plan: "team" })
    ids = Contact.insert_all!(500.times.map do |index|
      { workspace_id: @workspace.id, name: "Reader #{index}", locale: "en", external_id: "ref-#{index}",
        custom_attributes: { plan: index.even? ? "team" : "pro" } }
    end, returning: %w[id]).rows.flatten
    targets = ChannelIdentity.insert_all!(ids.map do |id|
      address = "reader#{id}@example.test"
      { contact_id: id, workspace_id: @workspace.id, channel_type: "email", subscribed: true, address: address,
        address_digest: ChannelIdentity.digest_for(@workspace.id, "email", address) }
    end, returning: %w[id]).rows.flatten
    MarketingPermission.insert_all!(targets.map do |id|
      { channel_identity_id: id, address_version: 1, topic: "updates", recorded_by_id: @author.id,
        granted_at: 1.day.ago, source: "Synthetic signup" }
    end)
    add_reader("excluded")
    assert_equal 501, @segment.preview[:count]
    audience = Broadcasts::Audience.new(@draft.reload)
    queries = 0
    capture = ->(event) do
      # Cold adapter metadata queries depend on test order. Budget every
      # application SELECT, including any extra lookups within a batch.
      queries += 1 if event.payload[:name] != "SCHEMA" && event.payload[:sql].start_with?("SELECT")
    end
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      review = audience.segment_review
      assert_equal [ 501, 501, {}, [] ], review.deconstruct
      assert_predicate review, :ready?
    end
    assert_operator queries, :<=, 17
    queries = 0
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      assert_equal [ @first.id, *targets ], audience.preview_identity_ids
    end
    assert_operator queries, :<=, 18
    approval = submit
    assert_equal [ @first.contact_id, *ids ], approval.snapshot.map { |row| row.first.to_i }
    last = ChannelIdentity.find(targets.last)
    Suppression.for_identity(last).create!(topic: "other")
    assert_predicate audience.segment_review, :ready?
    Suppression.for_identity(last).create!(topic: TopicUnsubscribe::ALL_TOPICS)
    assert_raises(Broadcast::InvalidRecipient) { submit }
    review = audience.segment_review
    assert_equal [ 501, 500, { unsubscribed: 1 }, [ [ ids.last, "Reader 499", :unsubscribed ] ] ], review.deconstruct
    assert_equal :ok, approval.decide!(@reviewer, "approved")
    queries = 0
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      checks = approval.check_frozen_recipients!
      assert_equal approval.snapshot.map(&:first), checks.pluck(:contact_id)
      assert_equal({ permission_recorded: 500, unsubscribed: 1 }, checks.pluck(:status).tally)
      assert_equal [ targets.last.to_s, :unsubscribed ], checks.last.values_at(:identity_id, :status)
    end
    assert_operator queries, :<=, 28
    assert_equal 1, BroadcastApproval.count
    assert_empty Delivery.all
  end

  test "draft review distinguishes opt-outs, suppression, missing permission, ambiguity and stale choices" do
    @draft.add_recipient!(contact_id: @first.contact_id, identity_id: @first.id)
    @first.update!(address: "changed@example.test")
    alternate = @first.contact.build_identity(channel_type: "email", address: "alternate@example.test")
    @first.contact.save!
    grant(alternate)
    second = add_reader("second")
    ContactTopicOptOut.for_identity(second).create!(topic: "updates")
    blocked = add_reader("blocked")
    AddressSuppression.for_identity(blocked).create!(reason: "manual")
    Suppression.for_identity(blocked).create!(topic: "updates")
    @workspace.contacts.create!(email: "imported@example.test")
    @workspace.contacts.create!(external_id: "without-email")
    other = add_reader("older-version")
    other.update!(address: "replacement@example.test")
    other.update!(subscribed: true)
    ambiguous = add_reader("multiple")
    ambiguous.contact.update!(email: "not-selected@example.test")
    extra = ambiguous.contact.build_identity(channel_type: "email", address: "extra@example.test")
    ambiguous.contact.save!
    grant(extra)
    audience = Broadcasts::Audience.new(@draft)
    review = audience.segment_review
    refute_predicate review, :ready?
    assert_equal 7, review.count
    assert_equal 0, review.eligible
    assert_equal({ address_changed: 1, unsubscribed: 1, suppressed: 1, no_permission: 2, no_address: 1, ambiguous: 1 }, review.issues)
    assert_raises(Broadcast::InvalidRecipient) { submit }
    assert_empty BroadcastApproval.all
  end

  private

  def submit
    BroadcastApproval.submit!(@draft, @author)
  end

  def grant(identity)
    identity.update!(subscribed: true)
    identity.marketing_permissions.create!(recorded_by: @author, granted_at: 1.day.ago, address_version: identity.address_version,
      topic: "updates", source: "Synthetic signup")
  end

  def add_reader(name)
    contact = @workspace.contacts.build(name: name, locale: "en")
    identity = contact.build_identity(channel_type: "email", address: "#{name}@example.test")
    contact.save!
    grant(identity)
    identity
  end
end
