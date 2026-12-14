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

  test "input checks cover the next slice and preserve the exact contact and identity pair" do
    @draft.update!(subject: "Hi {{ contact.name }}", body_markdown: "{{ contact.locale }} {{ contact.email }}")
    readers = [ @first ] + Array.new(500) { |index| add_reader("sample#{index}") }
    snapshot = readers.map { |identity| [ identity.contact_id.to_s, identity.id.to_s, "1" ] }
    inputs = Broadcasts::Intent.input_digests(@draft, snapshot)
    assert_equal 501, inputs.size
    last = readers.last
    expected = Broadcasts::Intent.digest("name" => "sample499", "locale" => "en", "email_digest" => last.address_digest)
    assert_equal expected, inputs.fetch(last.contact_id.to_s)
    mismatched = [ [ @first.contact_id.to_s, last.id.to_s, "1" ] ]
    assert_raises(Broadcasts::ContactText::Invalid) { Broadcasts::Intent.input_digests(@draft, mismatched) }

    last.contact.update!(name: nil)
    assert_raises(Broadcasts::ContactText::Invalid) { Broadcasts::Intent.input_digests(@draft, snapshot, previous: inputs) }
    last.update!(subscribed: false)
    assert_equal inputs, Broadcasts::Intent.input_digests(@draft, snapshot, previous: inputs)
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
