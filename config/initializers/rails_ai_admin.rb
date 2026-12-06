RailsAiAdmin.configure do |config|
  config.title = "RelayMill Administration"
  config.context_adapter = "AdminContext"
  config.authentication_path = "/operator/login" if Rails.env.test?
end
