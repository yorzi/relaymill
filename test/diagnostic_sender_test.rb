require_relative "../config/environment"
require "rails/test_help"

class DiagnosticSenderTest < ActiveSupport::TestCase
  class Fixture
    def self.valid_binding?(account)
      account.credentials == { "binding" => "fixture" }
    end

    def self.test_message(account:, user:, subject:, text:, html:)
      raise unless account.provider == "trial" && subject == "[Test] Bulletin" && text.include?("Test reader")
      raise unless user.email_address == "operator@example.test" && html.nil?

      :api_accepted
    end
  end

  class FixedTemplate
    def self.display_name
      "Fixture API"
    end

    def self.valid_binding?(account)
      Fixture.valid_binding?(account)
    end

    def self.setup_test(account:, user:)
      raise "Only the channel settings form can request the fixed template"
    end
  end

  class Qualified < Fixture
    def self.marketing_settings(account)
      { enabled: true, channel_revision: account.updated_at.utc.iso8601(6), postal_address: "45 River Lane, Bay City",
        postal_address_verified: true, public_origin: "https://studio.example.test", dkim_headers_verified: true,
        feedback_verified: true, receipt_scope: "a" * 64 }
    end

    def self.submit_marketing(account:, payload:)
      raise "No provider connection expected"
    end
  end

  setup do
    RelayMill::Senders::Registry.register(:trial, Fixture)
    @workspace = Workspace.create!(name: "Synthetic")
    @user = User.create!(email_address: "operator@example.test", password: SecureRandom.hex(24))
    @workspace.memberships.create!(role: "admin", user: @user)
    @account = @workspace.channel_accounts.build(provider: "trial", region: "", from_address: "sender@example.test",
      credentials: { "binding" => "fixture" })
  end

  test "retained engines can replay receipt changes through the original SES order" do
    assert_equal %w[unknown provider_accepted delivered bounced complained], Ses::Receipt::PRIORITY
    assert_same Broadcasts::ProviderReceipt::PRIORITY, Ses::Receipt::PRIORITY
  end

  test "only installed senders with matching bindings can be saved" do
    assert_predicate @account, :valid?
    @account.credentials = { "binding" => "another workspace" }
    refute_predicate @account, :valid?
    @account.provider = "absent"
    refute_predicate @account, :valid?
    @account.provider = "trial"
    @account.credentials = { "binding" => "fixture" }
    @account.region = "us-east-1"
    refute_predicate @account, :valid?
  end

  test "a diagnostic sender can test the rendered copy but cannot submit a campaign" do
    @account.save!
    assert_match(/Trial.*test only/i, @account.sender_label)
    I18n.with_locale(:"zh-CN") { assert_includes @account.sender_label, "仅试发" }
    draft = build_draft
    copy = Broadcasts::TestCopy.new(draft, @user)
    assert_equal :api_accepted, copy.deliver(revision: copy.revision)
    assert_nil Broadcasts::MarketingProfile.for(@account)
    refute_includes @workspace.channel_accounts.campaign_senders, @account
    assert_raises(BroadcastApproval::InvalidSubmission) { BroadcastApproval.submit!(draft, @user) }
    assert_empty draft.broadcast_approvals
    assert_empty draft.deliveries
  end

  test "a fixed setup template is never a preview of the draft" do
    RelayMill::Senders::Registry.register(:fixed_test, FixedTemplate)
    @account.update!(provider: "fixed_test")
    assert_predicate @account, :test_sender_available?
    refute_predicate @account, :draft_sender?
    assert_equal "Fixture API", ChannelAccount.provider_name("fixed_test")
    assert_equal "Unloaded", ChannelAccount.provider_name("unloaded")
    draft = build_draft
    copy = Broadcasts::TestCopy.new(draft, @user)
    refute_predicate copy, :ready?
    assert_nil copy.revision
    assert_equal :configuration, copy.deliver(revision: nil)
    assert_nil Broadcasts::MarketingProfile.for(@account)
    assert_raises(BroadcastApproval::InvalidSubmission) { BroadcastApproval.submit!(draft, @user) }
    assert_empty draft.deliveries
  end

  test "a retained draft cannot send if its adapter is no longer installed" do
    @account.save!
    draft = build_draft
    revision = Broadcasts::TestCopy.new(draft, @user).revision
    @account.update_column(:provider, "absent")
    copy = Broadcasts::TestCopy.new(draft.reload, @user)
    refute_predicate copy, :ready?
    assert_equal :configuration, copy.deliver(revision: revision)
    assert_raises(BroadcastApproval::InvalidSubmission) { BroadcastApproval.submit!(draft, @user) }
  end

  test "a broadcast extension needs a matching binding and verified sender, headers and feedback" do
    RelayMill::Senders::Registry.register(:qualified, Qualified)
    @account.update!(provider: "qualified")
    refute_predicate @account, :diagnostic_only?
    assert_equal "sender@example.test · Qualified", @account.sender_label
    profile = Broadcasts::MarketingProfile.for(@account)
    assert_equal "qualified:#{@workspace.id}:#{@account.id}:#{"a" * 64}", profile["receipt_route"]
    refute profile.key?("topic_arn")
    refute_includes @workspace.channel_accounts.campaign_senders, @account
    settings = Qualified.marketing_settings(@account)
    { feedback_verified: false, dkim_headers_verified: false, channel_revision: "old", receipt_scope: "",
      postal_address_verified: false, public_origin: "http://invalid" }.each do |key, value|
      copy = ChannelAccount.find(@account.id)
      copy.define_singleton_method(:extension_marketing_settings) { settings.merge(key => value) }
      assert_predicate copy, :diagnostic_only?
      assert_raises(BroadcastApproval::InvalidSubmission) { Broadcasts::MarketingProfile.for(copy) }
    end
    @account.credentials = { "binding" => "changed" }
    assert_predicate @account, :diagnostic_only?
    assert_nil Broadcasts::MarketingProfile.for(@account)
  end

  test "a verified extension complaint can arrive before the provider assigns a known ID" do
    RelayMill::Senders::Registry.register(:qualified, Qualified)
    @account.update!(provider: "qualified")
    contact = @workspace.contacts.build(name: "Maple")
    reader = contact.build_identity(channel_type: "email", address: "reader@example.test")
    reader.subscribed = true
    contact.save!
    reader.marketing_permissions.create!(address_version: 1, topic: "letters", granted_at: 1.day.ago, recorded_by: @user, source: "Fixture")
    draft = build_draft
    draft.add_recipient!(contact_id: contact.id, identity_id: reader.id)
    approval = BroadcastApproval.submit!(draft, @user)
    delivery = draft.deliveries.create!(workspace_id: @workspace.id, broadcast_approval: approval, contact_id: contact.id,
      channel_identity_id: reader.id, channel_type: "email", address_version: 1, channel_account_id: @account.id,
      status: "claiming", marketing: true)
    attempt, = Broadcasts::MarketingSubmission.prepare(delivery, draft, reader, approval.intent.fetch("marketing"))
    event = { account: @account, route: attempt.topic_arn, reference: attempt.reference, notification_id: "complaint-1",
      from: @account.from_address, to: reader.address }
    receipts = Broadcasts::ProviderReceipt
    refute receipts.record(**event, message_id: nil, status: "complained")
    refute receipts.record(**event, message_id: "", status: "delivered")
    { route: "", notification_id: nil, reference: nil, from: "else@example.test", to: "other@example.test" }.each do |key, value|
      refute receipts.record_reference_complaint(**event.merge(key => value))
    end
    refute receipts.record_reference_complaint(**event, reference: SecureRandom.uuid)
    assert_empty attempt.delivery_receipts
    assert_empty AddressSuppression.all

    2.times { assert receipts.record_reference_complaint(**event) }
    assert_nil attempt.reload.provider_message_id
    assert_equal "complained", delivery.reload.status
    assert_equal "complaint", AddressSuppression.sole.reason
    assert_equal "complained", attempt.delivery_receipts.sole.event
    assert receipts.record(**event, notification_id: "delivery-1", message_id: "provider-1", status: "delivered")
    assert_equal "provider-1", attempt.reload.provider_message_id
    refute receipts.record(**event, notification_id: "delivery-2", message_id: "provider-2", status: "delivered")
    assert receipts.record_reference_complaint(**event)
    assert_equal "complained", delivery.reload.status
    assert_equal 2, attempt.delivery_receipts.count
  end

  private

  def build_draft
    @workspace.broadcasts.create!(name: "Message", subject: "Bulletin", topic: "letters", channel_type: "email",
      body_markdown: "Hello {{ contact.name }}", channel_account: @account)
  end
end
