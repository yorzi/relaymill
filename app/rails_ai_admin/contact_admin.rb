class ContactAdmin < RailsAiAdmin::Resource
  model "Contact"
  key :contacts
  title :name
  disable :update, :destroy
  require_import_review

  fields do
    id :id
    email :email, required: true, index: false, show: false, edit: false
    text :name
    text :locale
    datetime :created_at
  end
end
