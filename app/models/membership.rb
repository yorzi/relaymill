class Membership < ApplicationRecord
  belongs_to :user
  belongs_to :workspace
  validates :role, inclusion: { in: %w[admin editor viewer] }

  def can_retry_delivery?
    approver? && %w[admin editor].include?(role)
  end
end
