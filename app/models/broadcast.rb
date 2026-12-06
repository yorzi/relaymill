class Broadcast < ApplicationRecord
  class InvalidRecipient < StandardError; end

  belongs_to :workspace
  has_many :broadcast_recipients
  validates :name, presence: true, length: { maximum: 160 }
  validates :topic, format: { with: MarketingPermission::TOPIC }
  validates :channel_type, inclusion: { in: [ "email" ] }
  attr_readonly :workspace_id, :channel_type, :topic

  def add_recipient!(contact_id:, identity_id:)
    with_lock do
      identity = workspace.contacts.find(contact_id).channel_identities.find_by!(id: identity_id, channel_type: channel_type)
      unless identity.recipient_status(topic: topic, version: identity.address_version) == :permission_recorded
        raise InvalidRecipient, "This address has no current permission for the broadcast topic."
      end

      recipient = broadcast_recipients.find_or_initialize_by(contact_id: contact_id)
      if recipient.persisted?
        unless recipient.channel_identity_id == identity.id && recipient.address_version == identity.address_version
          raise InvalidRecipient, "This contact already has a different selection in the draft."
        end
      else
        recipient.update!(workspace_id: workspace_id, channel_identity_id: identity.id, address_version: identity.address_version)
      end
      recipient
    end
  end
end
