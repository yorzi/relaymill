class ContactDeletion < ApplicationRecord
  belongs_to :workspace
  attr_readonly :workspace_id, :contact_id, :fingerprint

  # Read the persisted rows before dependent destroys or foreign key cascades.
  # The recovery host must have the same contact and dependent records, even
  # when the caller held stale associations or unsaved edits.
  def self.fingerprint_for(contact)
    scope = { workspace_id: contact.workspace_id, contact_id: contact.id }
    identities = ChannelIdentity.where(scope)
    permissions = MarketingPermission.where(channel_identity_id: identities.select(:id))
    dependents = [ identities, permissions, ContactTopicOptOut.where(scope) ].map do |relation|
      relation.order(:id).map(&:attributes_before_type_cast)
    end

    grants = TrackingConsent.where(marketing_permission_id: permissions.select(:id)).order(:id).map(&:attributes_before_type_cast)
    dependents << grants if grants.any?
    if ManualEmailOptOut.table_exists?
      records = ManualEmailOptOut.where(contact_topic_opt_out_id: ContactTopicOptOut.where(scope).select(:id))
        .order(:id).map(&:attributes_before_type_cast)
      dependents << records if records.any?
    end
    key = Rails.application.key_generator.generate_key("relaymill/contact-deletion/v1", 32)
    data = [ contact.attributes_before_type_cast, *dependents ]
    OpenSSL::HMAC.hexdigest("SHA256", key, JSON.generate(data, rfc8785: true))
  end

  def self.record!(id)
    contact = Contact.find_by(id: id)
    return unless contact

    create!(workspace_id: contact.workspace_id, contact_id: id, fingerprint: fingerprint_for(contact), deleted_at: Time.current)
  end
end
