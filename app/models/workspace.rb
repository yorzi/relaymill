class Workspace < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :llm_settings, dependent: :destroy
  validates :name, presence: true
end
