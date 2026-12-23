require_relative "../config/environment"
require "rails/test_help"

class ContactDeletionTest < ActiveSupport::TestCase
  setup do
    @workspace = Workspace.create!(name: "Test studio")
    @contact = @workspace.contacts.create!(email: "removed@example.test", name: "Synthetic reader")
    @identity = @contact.channel_identities.sole
    @operator = User.create!(email_address: "editor@example.test", password: SecureRandom.hex(16))
    @permission = @identity.marketing_permissions.create!(address_version: 1, topic: "updates", recorded_by: @operator,
      source: "Sample signup", granted_at: 1.day.ago)
  end

  test "destroy records the persisted contact and dependents without storing personal fields" do
    stale = Contact.find(@contact.id)
    stale.channel_identities.load
    stale.name = "Discarded edit"
    before = fingerprint
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "updates")))
    persisted = fingerprint
    refute_equal before, persisted
    assert_difference("ContactDeletion.count", 1) { stale.destroy! }

    row = ContactDeletion.find_by!(workspace: @workspace, contact_id: @contact.id)
    assert_equal persisted, row.fingerprint
    assert row.deleted_at
    assert_equal %w[contact_id deleted_at fingerprint id workspace_id], row.attributes.keys.sort
    refute_match(/removed|Synthetic|signup|updates|example/, row.to_json)
    refute ChannelIdentity.exists?(@identity.id)
    refute MarketingPermission.exists?(@permission.id)
    refute ContactTopicOptOut.exists?(contact_id: @contact.id)
    assert Suppression.for_identity(@identity).exists?(topic: "updates")
    assert_no_difference("ContactDeletion.count") { @contact.destroy! }
  end

  test "a changed profile, identity or permission no longer matches" do
    original = fingerprint
    @permission.update!(source: "Second sample")
    consent = fingerprint
    refute_equal original, consent
    @identity.update!(subscribed: true)
    identity = fingerprint
    refute_equal consent, identity
    @contact.update!(name: "Updated reader")
    refute_equal identity, fingerprint
  end

  test "manual opt-out evidence participates in deletion checks without changing earlier fingerprints" do
    TopicUnsubscribe.record!(TopicUnsubscribe.resolve(TopicUnsubscribe.issue(@identity, topic: "updates")))
    scope = ContactTopicOptOut.for_identity(@identity).sole
    before = fingerprint
    record = ManualEmailOptOut.create!(contact_topic_opt_out: scope, recorded_by: @operator, source: "phone")
    with_evidence = fingerprint
    refute_equal before, with_evidence
    @contact.destroy!
    assert_equal with_evidence, ContactDeletion.find_by!(contact_id: @contact.id).fingerprint
    refute ManualEmailOptOut.exists?(record.id)
    assert Suppression.for_identity(@identity).exists?(topic: "updates")
  end

  test "a rolled back destroy leaves no deletion evidence" do
    original = fingerprint
    ApplicationRecord.transaction(requires_new: true) do
      @contact.destroy!
      assert ContactDeletion.exists?(contact_id: @contact.id)
      raise ActiveRecord::Rollback
    end
    refute ContactDeletion.exists?(contact_id: @contact.id)
    assert_equal original, fingerprint
  end

  test "deletion records belong only to their original workspace" do
    other = Workspace.create!(name: "Other studio")
    other.contacts.create!(email: @contact.email).destroy!
    @contact.destroy!
    @workspace.destroy!
    refute ContactDeletion.exists?(workspace_id: @workspace.id)
    assert_equal 1, ContactDeletion.where(workspace: other).count
  end

  private

  def fingerprint
    ContactDeletion.fingerprint_for(Contact.find(@contact.id))
  end
end
