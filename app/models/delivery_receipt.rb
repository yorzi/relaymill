class DeliveryReceipt < ApplicationRecord
  belongs_to :delivery_attempt
end
