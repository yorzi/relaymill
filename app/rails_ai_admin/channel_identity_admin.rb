class ChannelIdentityAdmin < RailsAiAdmin::Resource
  model "ChannelIdentity"
  key :channel_identities
  title :id
  readonly

  fields do
    id :id
    integer :contact_id
    text :channel_type
    integer :address_version
    boolean :subscribed
  end
end
