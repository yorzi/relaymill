Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.log_level = :info
  config.force_ssl = true
  # The image ships its schema. Upgrades can write only to instance storage.
  config.active_record.dump_schema_after_migration = false
  if ENV["RELAYMILL_KEY_FILE"].present?
    keys = File.readlines(ENV.fetch("RELAYMILL_KEY_FILE"), chomp: true)
    unless keys.length == 4 && keys.uniq.length == 4 && keys.all? { |key| key.match?(/\A[a-f0-9]{64}\z/) }
      raise "Invalid instance key file"
    end
    config.secret_key_base = keys[0]
    config.active_record.encryption.primary_key = keys[1]
    config.active_record.encryption.deterministic_key = keys[2]
    config.active_record.encryption.key_derivation_salt = keys[3]
  end
end
