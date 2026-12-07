class BroadcastAdmin < RailsAiAdmin::Resource
  model "Broadcast"
  key :broadcasts
  title :name
  readonly

  fields do
    id :id
    text :name
    text :topic
    text :channel_type
    datetime :scheduled_at
  end
end
