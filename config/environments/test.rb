Rails.application.configure do
  if ENV["RELAYMILL_STORAGE_DIR"].present?
    config.paths["log"] = File.expand_path("test.log", ENV.fetch("RELAYMILL_STORAGE_DIR"))
  end
  config.enable_reloading = false
  config.eager_load = ENV["CI"].present?
  config.consider_all_requests_local = true
  config.action_controller.allow_forgery_protection = true
  config.hosts = %w[localhost 127.0.0.1 www.example.com]
  config.active_record.encryption.deterministic_key = SecureRandom.hex(32)
  config.active_record.encryption.primary_key = SecureRandom.hex(32)
  config.active_record.encryption.key_derivation_salt = SecureRandom.hex(32)
end
