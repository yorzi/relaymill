class Workspace < ApplicationRecord
  has_many :memberships, dependent: :destroy
  validates :name, presence: true
end
