require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/sequence_fixture"

class SequenceTest < ActionDispatch::IntegrationTest
  include SequenceFixture
  self.use_transactional_tests = false

  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "sequence-#{SecureRandom.hex(6)}"
    @password = SecureRandom.hex(16)
    @user = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: @password)
    @workspace = Workspace.create!(name: "Studio")
    @membership = @workspace.memberships.create!(user: @user, role: "admin", approver: true)
    setup_audience(@workspace, @user)
    @sequence = @workspace.sequences.create!(name: "Welcome")
    travel_to 1.minute.from_now
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
    Rails.application.config.x.ses_marketing = {}
    @workspace.sequences.destroy_all
    attempts = DeliveryAttempt.where(delivery_id: Delivery.where(workspace_id: @workspace.id).select(:id))
    DeliveryReceipt.where(delivery_attempt_id: attempts.select(:id)).delete_all
    attempts.delete_all
    [ Delivery, BroadcastRecipient, Suppression, AddressSuppression, ContactTopicOptOut, ContactDeletion ].each do |model|
      model.where(workspace_id: @workspace.id).delete_all
    end
    BroadcastApproval.where(broadcast_id: @workspace.broadcasts.select(:id)).delete_all
    MarketingPermission.where(channel_identity_id: ChannelIdentity.where(workspace_id: @workspace.id).select(:id)).delete_all
    @workspace.destroy!
    ContactDeletion.where(workspace_id: @workspace.id).delete_all
    @other&.destroy!
    @user.destroy!
  end

  test "concurrent approval and concurrent events consume two slots with durable first steps" do
    version = submit
    assert_equal [ :ok, :ok ], race(2) { SequenceVersion.find(version.id).decide!(@user, "approved") }
    assert_equal 1, @sequence.versions.current.count
    travel 5.minutes
    assert_equal [ true ] * 3, race(3) { |i| record_event(@attempts[i]) }
    assert_equal 2, @sequence.reload.used
    assert_equal 2, entries.open_records.count
    assert_equal "limit_reached", entries.where(status: "held").sole.reason
    entries.open_records.each do |entry|
      assert_equal version.steps.first, entry.current_step
      assert_equal Time.current + 5.minutes, entry.due_at
      assert_equal @sequence.period_start, entry.period_start
    end
    @attempts.each do |attempt|
      assert record_event(attempt, notification: attempt.delivery_receipts.sole.notification_id)
      assert record_event(attempt)
    end
    assert_equal 3, entries.count
    assert_equal 3, Delivery.where(workspace_id: @workspace.id).count
  end

  test "a pause, exit, revision and approval replay never replenish the active period" do
    original = approve
    travel 1.minute
    @attempts.first(2).each { |attempt| assert record_event(attempt) }
    first = entries.first
    anchor = first.period_start
    due = first.due_at
    assert_equal :ok, first.change!(@user, "pause")
    assert_equal :ok, first.change!(@user, "resume")
    assert_equal due, first.due_at
    assert_equal :ok, first.change!(@user, "exit")
    assert_equal :conflict, first.change!(@user, "resume")
    @steps.first[:body_markdown] = "Edited"
    current = approve(period_hours: 6, period_limit: 5)
    assert_equal "superseded", original.reload.status
    assert_equal :conflict, original.decide!(@user, "approved")
    assert_equal [ "manual_exit", "superseded" ], entries.pluck(:reason)
    travel 1.minute
    assert_equal :ok, current.decide!(@user, "approved")
    assert record_event(@attempts.last)
    assert_equal "limit_reached", entries.last.reason
    assert_equal [ anchor, 24, 2, 2 ], [ @sequence.reload.period_start, @sequence.period_hours, @sequence.period_limit, @sequence.used ]

    late, fresh = broadcast_to(@readers.first(2))
    travel_to anchor + 24.hours
    assert record_event(late, time: 1.second.ago)
    assert_equal "past_period", entries.last.reason
    assert record_event(fresh)
    assert_equal "running", entries.last.status
    assert record_event(@attempts.last)
    assert_equal 5, entries.count
    assert_equal [ anchor + 24.hours, 6, 5, 1 ], [ @sequence.reload.period_start, @sequence.period_hours, @sequence.period_limit, @sequence.used ]
  end

  test "explicit expansion preserves use, suppressions, and the first window" do
    first = approve(period_limit: 1)
    travel 1.minute
    assert record_event(@attempts.first)
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@readers.first, topic: "welcome")))
    assert_equal "stopped", entries.sole.status
    assert_equal 1, @sequence.reload.used
    approve(expand_now: true)
    travel 1.minute
    assert record_event(@attempts.second)
    assert record_event(@attempts.last)
    assert_equal first.decided_at, @sequence.reload.period_start
    assert_equal 2, @sequence.used
    assert_equal [ "stopped", "running", "held" ], entries.pluck(:status)
    assert record_event(@attempts.second, type: "Complaint")
    assert_equal 0, entries.open_records.count
    assert_equal 2, @sequence.used
  end

  test "decisions bind to one workspace and version and invalid revisions roll back" do
    @other = Workspace.create!(name: "Elsewhere")
    other = @other.sequences.create!(name: "Other")
    assert_raises(BroadcastApproval::Forbidden) { SequenceVersion.submit!(other, @user, attributes: @fields, steps: @steps) }
    @other.memberships.create!(user: @user, role: "admin", approver: true)
    assert_raises(SequenceVersion::Invalid) { SequenceVersion.submit!(other, @user, attributes: @fields, steps: @steps) }
    assert_raises(ActiveRecord::RecordInvalid) { submit(until_revoked: false) }
    assert_raises(ActiveRecord::RecordInvalid) { submit(period_limit: 0) }
    version = submit
    @membership.update!(approver: false)
    assert_raises(BroadcastApproval::Forbidden) { version.decide!(@user, "approved") }
    @membership.update!(approver: true)
    assert_equal :ok, version.decide!(@user, "approved")
    assert_raises(SequenceVersion::Conflict) { SequenceVersion.submit!(@sequence, @user, attributes: @fields, steps: @steps) }
    @steps.reverse!
    assert_raises(SequenceVersion::Invalid) { submit }
    @steps.first[:subject] = "{{ contact.unknown }}"
    assert_raises(ActiveRecord::RecordInvalid) { submit }
    assert_equal version, @sequence.versions.current.sole
    assert_equal "approved", version.reload.status
    assert_equal "Edition one for Sample reader.", version.steps.first.preview.text
    assert_equal :ok, version.decide!(@user, "revoked")
    assert_equal :conflict, version.decide!(@user, "approved")
  end

  test "missing, tied and backdated events cannot use later approval or later permission" do
    version = approve
    travel 1.minute
    [ nil, version.decided_at, version.decided_at - 1.second ].each_with_index do |time, i|
      assert record_event(@attempts[i], time: time)
    end
    assert_equal %w[time_unproven order_unproven before_approval], entries.pluck(:reason)
    @steps.first[:topic] = "editorial"
    approve
    attempts = broadcast_to(@readers)
    travel 1.minute
    old = Time.current
    travel 1.minute
    permit_topic(@readers.first, "editorial")
    assert record_event(attempts.first, time: old)
    assert record_event(attempts.second)
    assert record_event(attempts.last, time: 1.hour.from_now)
    assert_equal %w[permission_unproven no_permission time_unproven], entries.last(3).map(&:reason)
    assert_equal 0, @sequence.reload.used
  end

  test "source, enabled time, address and term are checked separately" do
    foreign = broadcast_to(@readers.first(1), topic: "welcome").sole
    approve(starts_at: 1.minute.from_now, ends_at: 5.minutes.from_now, until_revoked: false)
    assert record_event(foreign)
    assert_empty entries
    assert record_event(@attempts.first)
    travel 2.minutes
    @readers.second.update!(address: "changed@example.test")
    assert record_event(@attempts.second, address: "linden@example.test")
    assert record_event(@attempts.last)
    assert_equal [ "not_started", "address_changed", nil ], entries.pluck(:reason)
    travel 3.minutes
    RefreshSequenceVersionsJob.perform_now
    assert_equal "expired", entries.last.reason
    assert_equal 1, @sequence.reload.used
  end

  test "the frozen segment must be provable at both times and changes invalidate approval" do
    rule = { "op" => "AND", "rules" => [ { "field" => "contacts.name", "operator" => "eq", "value" => "Alder" } ] }
    segment = @workspace.segments.create!(name: "First", predicate: rule)
    version = approve(segment_id: segment.id)
    travel 2.minutes
    @readers.second.contact.update!(name: "Alder")
    @attempts.each { |attempt| assert record_event(attempt, time: 1.minute.ago) }
    assert_equal [ nil, "audience_unproven", "outside_segment" ], entries.pluck(:reason)
    rule["rules"][0]["value"] = "Maple"
    segment.update!(predicate: rule)
    assert_equal "superseded", version.reload.status
    assert_equal "stopped", entries.first.status
  end

  test "one member cannot repeat with another source event or overlap across periods" do
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    extra = 3.times.map { broadcast_to(@readers.first(1)).sole }
    travel 1.minute
    assert record_event(extra.first)
    assert_equal "already_active", entries.last.reason
    entries.first.change!(@user, "exit")
    assert record_event(extra.second)
    assert_equal "already_enrolled", entries.last.reason
    travel 24.hours
    assert record_event(extra.last)
    assert_equal "running", entries.last.status
    @readers.first.contact.destroy!
    assert_equal "stopped", entries.last.status
  end

  test "sender changes, revocation and recovery pause never transfer open work" do
    version = approve
    travel 1.minute
    assert record_event(@attempts.first)
    assert_equal :ok, version.decide!(@user, "revoked")
    assert_equal "revoked", entries.first.reason
    current = approve
    travel 1.minute
    prior = ENV["RELAYMILL_PAUSE_DISPATCH"]
    begin
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      assert record_event(@attempts.second)
    ensure
      ENV["RELAYMILL_PAUSE_DISPATCH"] = prior
    end
    assert_equal "dispatch_paused", entries.last.reason
    assert record_event(@attempts.last)
    @account.update!(from_address: "changed@example.test")
    assert_equal "superseded", current.reload.status
    assert_equal "stopped", entries.last.status
    assert_equal 2, @sequence.reload.used
  end

  test "review links keep the requested version through login and cannot grant approval across scopes" do
    version = submit
    path = review_workspace_sequence_path(@workspace, @sequence, version)
    get path
    assert_redirected_to new_session_path
    follow_redirect!
    token = css_select('meta[name="csrf-token"]').sole["content"]
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: token }
    assert_redirected_to path
    follow_redirect!
    assert_response :success
    assert_select "details[open] .submitted-body", count: 2
    assert_select ".submitted-body", text: "Edition one for Sample reader."
    token = css_select('meta[name="csrf-token"]').sole["content"]
    decision = { decision: "approved", authenticity_token: token }
    @membership.update!(approver: false)
    post decide_workspace_sequence_path(@workspace, @sequence, version), params: decision
    assert_response :forbidden
    @membership.update!(approver: true)
    other = @workspace.sequences.create!(name: "Separate")
    post decide_workspace_sequence_path(@workspace, other, version), params: decision
    assert_response :not_found
    @other = Workspace.create!(name: "Separate")
    post decide_workspace_sequence_path(@other, @sequence, version), params: decision
    assert_response :not_found
    assert_equal "pending", version.reload.status
    newer = submit
    post decide_workspace_sequence_path(@workspace, @sequence, version), params: decision
    assert_response :conflict
    assert_equal "pending", newer.reload.status
    get path
    assert_select ".submitted-body", text: "Edition one for {{ contact.name }}."
    assert_select "button", text: "Approve sequence", count: 0
    assert_no_difference "DeliveryAttempt.count" do
      post decide_workspace_sequence_path(@workspace, @sequence, newer), params: decision
      assert_response :see_other
      travel 1.minute
      assert record_event(@attempts.first)
      follow_redirect!
      assert_select "article", count: 1
      @membership.update!(role: "viewer")
      post change_workspace_sequence_path(@workspace, @sequence, newer, entries.sole), params: decision.merge(operation: "pause")
      assert_response :forbidden
      assert_equal "running", entries.sole.status
    end
  end

  test "an expired step cannot start or resume, and leaving a segment stops the open entry" do
    @steps.first[:expires_minutes] = 10
    approve
    travel 1.minute
    assert record_event(@attempts.first)
    assert_equal :ok, entries.sole.change!(@user, "pause")
    travel 10.minutes
    assert record_event(@attempts.second, time: 10.minutes.ago)
    assert_equal :conflict, entries.first.change!(@user, "resume")
    assert_equal %w[step_expired step_expired], entries.pluck(:reason)
    assert_equal 1, @sequence.reload.used
    rule = { "op" => "AND", "rules" => [ { "field" => "contacts.name", "operator" => "eq", "value" => "Maple" } ] }
    segment = @workspace.segments.create!(name: "Third", predicate: rule)
    approve(segment_id: segment.id)
    travel 1.minute
    assert record_event(@attempts.last)
    assert_equal "running", entries.last.status
    @readers.last.contact.update!(name: "Changed")
    assert_equal "outside_segment", entries.last.reason
    assert_equal 2, @sequence.reload.used
  end

  private

  def submit(**overrides)
    SequenceVersion.submit!(@sequence, @user, attributes: @fields.merge(overrides), steps: @steps,
      replaces: @sequence.versions.maximum(:id))
  end

  def approve(**overrides)
    version = submit(**overrides)
    assert_equal :ok, version.decide!(@user, "approved")
    version
  end

  def entries
    @sequence.enrollments.order(:id)
  end

  def race(count, &block)
    ready = Queue.new
    release = Queue.new
    threads = count.times.map do |i|
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do
          ready << i
          release.pop
          block.call(i)
        end
      end
    end
    count.times { ready.pop }
    count.times { release << true }
    threads.map(&:value)
  end
end
