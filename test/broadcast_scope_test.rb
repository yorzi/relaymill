require_relative "../config/environment"
require "rails/test_help"
require_relative "support/approval_comparison"

class BroadcastScopeTest < ActionDispatch::IntegrationTest
  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "scope-#{SecureRandom.hex(6)}"
    @workspace = Workspace.create!(name: "North <studio>")
    @other = Workspace.create!(name: "South")
    @viewer = User.create!(email_address: "viewer@example.test", password: SecureRandom.hex(16))
    @author = User.create!(email_address: "author@example.test", password: SecureRandom.hex(16))
    @workspace.memberships.create!(user: @viewer, role: "viewer")
    @workspace.memberships.create!(user: @author, role: "editor", approver: true)
    @draft = @workspace.broadcasts.create!(name: "Monthly", channel_type: "email", topic: "news")
    get new_session_path
    post session_path, params: { email_address: @viewer.email_address, password: @viewer.password, authenticity_token: csrf }
    assert_redirected_to root_path
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
  end

  test "128 frozen contacts include one replacement, a new identity and a revised address without consulting live names" do
    contact = @workspace.contacts.create!(name: "Live Sample Birch", email: "current@example.test")
    prior = 128.times.map { |i| [ (contact.id + i).to_s, (500 + i).to_s, "1" ] }
    approved = review(prior, "superseded", decided: true)
    review(prior.take(3), "rejected", decided: true)
    review(prior.take(2), "superseded")
    rows = prior.drop(1).map(&:dup)
    rows[0][1] = "998"
    rows[1][2] = "2"
    rows << [ (contact.id + 128).to_s, "999", "1" ]
    current = review(rows, "pending", from: "replacement@example.test", changes: {
      "subject" => "Revised", "scheduled_at_iso8601" => "2030-04-03T02:00:00.000000Z",
      "segment_id" => "6", "segment_predicate_json" => { "private" => "hidden rule" }
    })
    path = review_path(current, results: "unconfirmed", after: 4)
    before = @draft.broadcast_approvals.order(:id).pluck(:status, :updated_at)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      get path
      assert_response :success
      assert_select ".approval-workspace bdi", text: @workspace.name
      assert_select "#approval-comparison a[href=?]", review_path(approved)
      assert_select ".scope-counts", text: /\+1 added · −1 removed.*Identity changes 1 · Address version changes 1/m
      assert_select ".scope-settings", text: "Changed · Subject or body · Sender · Scheduled time · Segment or rules"
      assert_select "#approval-comparison p", text: "Segment #6"
      assert_select "#approval-comparison p", text: /Removed contacts.*##{contact.id}\z/
      assert_select "#frozen-recipients li span", text: "Previously identity #501 · Version 1"
      assert_select "#frozen-recipients li span", text: "Previously identity #502 · Version 1"
      assert_select "main form", count: 0
      assert_select "details code", text: current.intent_digest
      refute_match(/hidden rule|Live Sample Birch|current@example\.test|original@example\.test/, response.body)

      ids = []
      [ 50, 50, 28 ].each_with_index do |size, index|
        assert_select "#frozen-recipients li", count: size
        ids.concat(css_select("#frozen-recipients li > strong").map { |row| row.text.delete_prefix("Contact #") })
        break if index == 2

        next_link = css_select("#frozen-recipients a[rel=next]").sole["href"]
        assert_equal review_path(current, results: "unconfirmed", after: 4, recipients_page: index + 2, anchor: "frozen-recipients"), next_link
        get next_link
        assert_response :success
        assert_select "#frozen-recipients[open]"
      end
      assert_equal rows.map(&:first), ids
      assert_select "#frozen-recipients li strong", text: "Added", count: 1
      assert_select "#frozen-recipients a[rel=next]", count: 0
      get css_select("#frozen-recipients a[rel=prev]").sole["href"]
      assert_select "#frozen-recipients p", text: "Page 2 of 3"
      assert_select "main form", count: 0
    end
    assert_equal before, @draft.broadcast_approvals.order(:id).pluck(:status, :updated_at)
  end

  test "a rejection, a superseded submission and a different broadcast are not approval evidence" do
    rows = [ %w[1 11 1] ]
    other_draft = @workspace.broadcasts.create!(name: "Another", topic: "news", channel_type: "email")
    review(rows, "revoked", decided: true, draft: other_draft)
    review(rows, "rejected", decided: true)
    review(rows, "superseded")
    review(rows, "revoked")
    old = review(rows, "superseded")
    recent = review(rows, "revoked", decided: true)
    @viewer.update!(locale: "zh-CN")
    get review_path(old)
    assert_select "#approval-comparison p", text: "此广播没有可核实的更早批准记录。"
    assert_select "#approval-comparison a, .scope-counts", count: 0
    current = review([ %w[2 12 1] ], "pending")
    get review_path(current)
    assert_select "#approval-comparison a[href=?]", review_path(recent)
    assert_select ".scope-counts", text: /\+1 新增 · −1 移除/
    assert_select "#approval-comparison p", text: "邮件原文与投递设置未变。"
    assert_select "#frozen-recipients li strong", text: "新增"
    get workspace_broadcast_approval_path(@other, @draft, current)
    assert_response :not_found
  end

  test "older requests with missing settings or ambiguous identifiers get no invented comparison" do
    review([ %w[1 11 1], %w[1 12 1] ], "revoked", decided: true, omit: %w[scheduled_at_iso8601 segment_predicate_json])
    get review_path(review([ %w[1 11 1] ], "pending", changes: { "scheduled_at_iso8601" => "2031-01-01T00:00:00Z" }))
    assert_select ".scope-counts, .scope-settings", count: 0
    assert_select "#approval-comparison p", text: /saved lists are incomplete/
    assert_select "#approval-comparison p", text: /Insufficient records to compare · Scheduled time · Segment or rules/
  end

  test "a later personalized reader changed even though the message source and the entire audience stayed the same" do
    previous, current = ApprovalComparison.seed(@workspace, @author)
    @draft = current.broadcast
    changed_id = current.snapshot.last.first
    Contact.find(changed_id).update!(name: "Reader 51")
    path = review_path(current, results: "unconfirmed", after: 4)
    assert_no_difference %w[BroadcastApproval.count Delivery.count DeliveryAttempt.count SolidQueue::Job.count] do
      get path
      assert_response :success
      assert_select ".scope-inputs", text: /Personalized values changed for 1 recipient on both lists/
      assert_select ".scope-counts", text: /\+0 added · −0 removed.*Identity changes 0 · Address version changes 0/m
      assert_select "#approval-comparison p", text: /delivery settings are unchanged/, count: 0
      assert_select "#frozen-recipients .input-change", count: 0
      jump = css_select(".scope-inputs a").sole["href"]
      assert_equal review_path(current, results: "unconfirmed", after: 4, recipients_page: 2, anchor: "frozen-recipients"), jump
      get jump
      assert_select "#frozen-recipients[open] li", count: 1, text: /Contact ##{changed_id}/
      assert_select "#frozen-recipients .input-change", text: "Personalized values changed"
      refute_match(/Edited Reader|Reader 51|reader51@example\.test/, response.body)
      [ previous, current ].each do |request|
        refute_includes response.body, request.recipient_input_digests.fetch(changed_id)
      end
      @viewer.update!(locale: "zh-CN")
      get jump
      assert_select ".scope-inputs", text: /两次名单中有 1 人的个性化字段值发生变化/
      assert_select "#frozen-recipients .input-change", text: "个性化字段值有变"
      assert_select "main form", count: 0
    end
  end

  test "only changes for shared readers count and the links skip pages without changes" do
    prior = 102.times.map { |i| [ (i + 1).to_s, (500 + i).to_s, "1" ] }
    inputs = prior.to_h { |id,| [ id, Broadcasts::Intent.digest("name" => "Reader #{id}") ] }
    message = { "subject" => "Hi {{ contact.name }}" }
    review(prior, "revoked", decided: true, inputs:, changes: message)
    rows = prior.drop(1) + [ %w[103 800 1] ]
    updated = inputs.except("1")
    %w[2 102 103].each { |id| updated[id] = Broadcasts::Intent.digest("name" => "Changed #{id}") }
    current = review(rows, "pending", inputs: updated, changes: message)
    get review_path(current)
    assert_select ".scope-counts", text: /\+1 added · −1 removed/
    assert_select ".scope-inputs", text: /Personalized values changed for 2 recipients on both lists/
    [ 1, 3, 1 ].each do |page|
      link = css_select(".scope-inputs a").sole["href"]
      assert_equal review_path(current, recipients_page: page, anchor: "frozen-recipients"), link
      get link
      assert_select "#frozen-recipients[open] .input-change", count: 1
      assert_equal(page == 1 ? "Contact #2" : "Contact #102", css_select(".input-change").sole.parent.parent.at_css("strong").text)
    end
  end

  test "a different set of fields does not imply a personal data change for every reader" do
    rows = [ %w[1 11 1] ]
    names = { "1" => Broadcasts::Intent.digest("name" => "Alder") }
    review(rows, "revoked", decided: true, inputs: names, changes: { "subject" => "Hi {{ contact.name }}" })
    language = { "1" => Broadcasts::Intent.digest("locale" => "en") }
    get review_path(review(rows, "pending", inputs: language, changes: { "subject" => "Language {{ contact.locale }}" }))
    assert_select ".scope-settings", text: "Changed · Subject or body · Personalization fields"
    assert_select ".scope-inputs, .input-change", count: 0
  end

  test "incomplete or inconsistent saved input records cannot report a match or a changed reader" do
    rows = [ %w[1 11 1], %w[2 12 1] ]
    names = { "1" => Broadcasts::Intent.digest("name" => "Alder"), "2" => Broadcasts::Intent.digest("name" => "Elm") }
    message = { "subject" => "Hi {{ contact.name }}" }
    review(rows, "revoked", decided: true, inputs: names, changes: message)
    [ [ nil, {} ], [ names.except("1"), {} ], [ names.merge("2" => "incomplete"), {} ],
      [ names.except("2").merge("3" => names["2"]), {} ], [ names, { "rendered_inputs_digest" => "0" * 64 } ],
      [ names, { "recipient_snapshot_digest" => "0" * 64 } ] ].each do |inputs, missing|
      get review_path(review(rows, "superseded", inputs:, changes: message.merge(missing)))
      assert_response :success
      assert_select ".scope-inputs, .input-change, .scope-settings", count: 0
      assert_select "#approval-comparison p", text: /Insufficient records to compare · Personalization fields/
      assert_select "#approval-comparison p", text: /delivery settings are unchanged/, count: 0
    end
    get review_path(review(rows, "pending", inputs: names, changes: message))
    assert_select "#approval-comparison p", text: /delivery settings are unchanged/
    assert_select ".scope-inputs, .input-change", count: 0
  end

  test "only bounded recipient pages survive an explicit workspace switch" do
    current = review(51.times.map { |i| [ (i + 1).to_s, (i + 101).to_s, "1" ] }, "pending")
    [ "0", "-1", "3", "wrong", "1" * 25, [ "2" ] ].each do |value|
      get review_path(current, recipients_page: value)
      assert_response :bad_request
    end
    get "#{review_path(current)}?recipients_page=1&recipients_page=2"
    assert_response :bad_request
    @other.memberships.create!(user: @viewer, role: "viewer")
    get root_path
    post select_workspace_path(@other), params: { authenticity_token: csrf }
    get review_path(current, recipients_page: 0)
    assert_response :not_found
    path = review_path(current, recipients_page: 2)
    get path
    assert_select "#approval-comparison", count: 0
    post workspace_switch_path, params: { switch_token: css_select("input[name=switch_token]").sole["value"], authenticity_token: csrf }
    assert_redirected_to path
    follow_redirect!
    assert_select "#frozen-recipients[open] li", count: 1, text: /Contact #51/
  end

  private

  def csrf
    css_select('meta[name="csrf-token"]').sole["content"]
  end

  def review_path(request, **options)
    workspace_broadcast_approval_path(@workspace, @draft, request, **options)
  end

  def review(rows, status, decided: false, draft: @draft, from: "original@example.test", changes: {}, omit: [], inputs: nil)
    intent = { "topic" => draft.topic, "subject" => "Original", "body_markdown" => "Notes", "template_id" => nil,
      "template_revision_digest" => nil, "channel_account_id" => "4", "scheduled_at_iso8601" => nil,
      "segment_id" => nil, "segment_predicate_json" => nil }
    if inputs
      intent["rendered_inputs_digest"] = Broadcasts::Intent.digest(inputs)
      intent["recipient_snapshot_digest"] = Broadcasts::Intent.digest(rows)
    end
    intent = intent.merge(changes).except(*omit)
    draft.broadcast_approvals.create!(status:, submitted_by: @author, snapshot: rows, intent:, recipient_input_digests: inputs || {},
      intent_digest: Broadcasts::Intent.digest(intent), sender: { "from_address" => from, "provider" => "aws_ses" },
      decided_by: (decided ? @author : nil), decided_at: (Time.current if decided))
  end
end
