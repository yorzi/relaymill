class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :delete_all
  has_many :memberships, dependent: :destroy
  has_many :workspaces, through: :memberships

  normalizes :email_address, with: ->(address) { address.strip.downcase }
  validates :email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: true
  validates :password, length: { minimum: 12 }, allow_nil: true
  validates :locale, inclusion: { in: %w[en zh-CN] }

  def instance_operator?
    persisted? && InstanceBootstrap.exists?(operator_id: id)
  end
end
