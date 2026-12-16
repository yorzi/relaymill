require_relative "boot"
require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "action_cable/engine"
require "rails/test_unit/railtie"
require_relative "../lib/relay_mill/log_formatter"
Bundler.require(*Rails.groups)

module RelayMill
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib(ignore: %w[assets tasks])
    config.paths["db/migrate"] << RailsAiAdmin::Engine.root.join("db/migrate").to_s
    config.active_job.queue_adapter = :solid_queue
    config.active_job.log_arguments = false
    # Debug logging includes raw malformed input and SQL bindings before
    # request filters can run. Keep the same level in tests and on the host.
    config.log_level = :info
    config.log_formatter = RelayMill::LogFormatter.new
    config.solid_queue.connects_to = { database: { writing: :queue } }
    config.cache_store = :solid_cache_store
    config.filter_parameters += %i[email password invite_code passphrase token secret authorization api_key access_key credentials address contact.name permission.source tracking.source predicate body_markdown subject external_id]
    config.filter_parameters += %i[code_challenge code_verifier redirect_uri consent_id review_digest]
    config.filter_parameters += [ /\A(?:code|state)\z/i ]
    config.filter_redirect += [ %r{/oauth/authorize(?:\?|\z)} ]
    config.filter_parameters += %i[recipient webhook_url endpoint username signature contact.tags contact.revision custom_attributes lookup]
    config.filter_parameters += [ /\A(?:Message|Signature|SigningCertURL|TopicArn|subject|brief|arguments)\z/i ]
  end
end
