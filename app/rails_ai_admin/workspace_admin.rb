class WorkspaceAdmin < RailsAiAdmin::Resource
  model "Workspace"
  key :workspaces
  title :name
  disable :create, :destroy

  fields do
    id :id
    text :name, required: true
    datetime :created_at, readonly: true
  end
end
