class Session < ApplicationRecord
  belongs_to :user

  def self.from_request(controller)
    id = controller.session[:login_id]
    find_by(id: id) if id
  end
end
