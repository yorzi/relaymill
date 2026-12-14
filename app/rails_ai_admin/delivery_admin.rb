class DeliveryAdmin < RailsAiAdmin::Resource
  model "Delivery"
  key :deliveries
  title :id
  readonly

  fields do
    id :id
    integer :broadcast_id
    integer :sequence_enrollment_id
    integer :sequence_step_id
    integer :contact_id
    text :status
    text :suppression_reason
    datetime :created_at
  end
end
