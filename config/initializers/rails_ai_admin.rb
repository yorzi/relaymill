RailsAiAdmin.configure do |config|
  config.title = "RelayMill Administration"
  config.context_adapter = "AdminContext"
  config.authentication_path = "/session/new"
end
