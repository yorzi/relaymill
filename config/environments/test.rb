Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = ENV["CI"].present?
  config.consider_all_requests_local = true
  config.action_controller.allow_forgery_protection = true
  config.hosts = %w[localhost 127.0.0.1 www.example.com]
end
