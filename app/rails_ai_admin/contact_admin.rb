class ContactAdmin < RailsAiAdmin::Resource
  model "Contact"
  key :contacts
  title :name
  readonly

  fields do
    id :id
    text :name
    text :locale
    datetime :created_at
  end
end
