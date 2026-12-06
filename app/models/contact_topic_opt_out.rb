class ContactTopicOptOut < ApplicationRecord
  belongs_to :contact

  def self.for_identity(identity)
    where(workspace_id: identity.workspace_id, contact_id: identity.contact_id, channel_type: identity.channel_type)
  end
end
