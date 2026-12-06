class Membership < ApplicationRecord
  belongs_to :user
  belongs_to :workspace
  validates :role, inclusion: { in: %w[admin editor viewer] }
end
