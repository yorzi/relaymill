class BroadcastRecipient < ApplicationRecord
  belongs_to :broadcast
  belongs_to :contact, foreign_key: %i[workspace_id contact_id], primary_key: %i[workspace_id id], optional: true
  attr_readonly :workspace_id, :broadcast_id, :contact_id, :channel_identity_id, :address_version

  Review = Data.define(:status, :address)

  def review
    self.class.review_for(broadcast, contact_id, channel_identity_id, address_version)
  end

  def self.review_for(broadcast, contact_id, channel_identity_id, address_version)
    # A changed or deleted selection never falls back to another identity on the contact.
    identity = ChannelIdentity.find_by(id: channel_identity_id, workspace_id: broadcast.workspace_id,
      contact_id: contact_id, channel_type: broadcast.channel_type)
    return Review.new(:identity_removed, nil) unless identity

    status = identity.recipient_status(topic: broadcast.topic, version: address_version)
    Review.new(status, identity.address_version == address_version ? identity.address : nil)
  end
end
