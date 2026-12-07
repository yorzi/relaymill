class BroadcastApprovalAdmin < RailsAiAdmin::Resource
  model "BroadcastApproval"
  key :broadcast_approvals
  title :id
  readonly

  fields do
    id :id
    integer :broadcast_id
    text :status
    text :schedule_state
    datetime :decided_at
  end
end
