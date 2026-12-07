class AddressSuppressionAdmin < RailsAiAdmin::Resource
  model "AddressSuppression"
  key :address_suppressions
  title :id
  readonly

  fields do
    id :id
    text :channel_type
    text :reason
    datetime :created_at
  end
end
