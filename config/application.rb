require_relative "boot"
require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "action_cable/engine"
require "rails/test_unit/railtie"
Bundler.require(*Rails.groups)

module RelayMill
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib(ignore: %w[assets tasks])
    config.paths["db/migrate"] << RailsAiAdmin::Engine.root.join("db/migrate").to_s
    config.active_job.queue_adapter = :solid_queue
    config.solid_queue.connects_to = { database: { writing: :queue } }
    config.cache_store = :solid_cache_store
    config.filter_parameters += %i[email password invite_code passphrase token secret authorization api_key access_key credentials address contact.name permission.source tracking.source predicate body_markdown subject external_id]
    config.filter_parameters += [ /\A(?:Message|Signature|SigningCertURL|TopicArn|subject|brief|arguments)\z/i ]
  end
end
