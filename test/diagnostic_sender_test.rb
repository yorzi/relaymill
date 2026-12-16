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

  setup do
    RelayMill::Senders::Registry.register(:trial, Fixture)
    @workspace = Workspace.create!(name: "Synthetic")
    @user = User.create!(email_address: "operator@example.test", password: SecureRandom.hex(24))
    @workspace.memberships.create!(role: "admin", user: @user)
    @account = @workspace.channel_accounts.build(provider: "trial", region: "", from_address: "sender@example.test",
      credentials: { "binding" => "fixture" })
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

  private

  def build_draft
    @workspace.broadcasts.create!(name: "Message", subject: "Bulletin", topic: "letters", channel_type: "email",
      body_markdown: "Hello {{ contact.name }}", channel_account: @account)
  end
end
