class SuppressionAdmin < RailsAiAdmin::Resource
  model "Suppression"
  key :suppressions
  title :id
  readonly

  fields do
    id :id
    text :topic
    text :channel_type
    datetime :created_at
  end
end
