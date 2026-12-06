class AddressSuppression < ApplicationRecord
  belongs_to :workspace

  def self.for_identity(identity)
    where(workspace_id: identity.workspace_id, channel_type: identity.channel_type, address_digest: identity.address_digest)
  end
end
