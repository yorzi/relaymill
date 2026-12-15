require "ruby_llm"

class ModelConnectionCheck
  def self.call(setting)
    return :invalid_model unless LlmSetting::MODEL_ID.match?(setting.model)

    OutboundCalls.check_transactions!
    config = RubyLLM::Configuration.new
    config.connect_timeout = 5
    config.request_timeout = 5
    config.max_retries = 0
    config.log_bodies = false

    case setting.provider
    when "openai"
      config.faraday_adapter = ModelTransport::OpenAI
      config.openai_api_base = "https://#{ModelTransport::OpenAI::HOST}/v1"
      config.openai_api_key = setting.api_key
      config.openai_project_id = config.openai_organization_id = nil
      client = RubyLLM::Providers::OpenAI.new(config)
      path = "models/#{setting.model}"
    when "anthropic"
      config.faraday_adapter = ModelTransport::Anthropic
      config.anthropic_api_base = "https://#{ModelTransport::Anthropic::HOST}"
      config.anthropic_api_key = setting.api_key
      client = RubyLLM::Providers::Anthropic.new(config)
      path = "v1/models/#{setting.model}"
    else
      return :invalid_model
    end

    response = client.connection.get(path)
    if response.status == 200 && response.body.is_a?(Hash) && response.body["id"].is_a?(String) && response.body["id"].present?
      :available
    else
      :unavailable
    end
  rescue RubyLLM::UnauthorizedError, RubyLLM::ForbiddenError
    :denied
  rescue RubyLLM::RateLimitError
    :rate_limited
  rescue RubyLLM::Error => error
    error.response&.status == 404 ? :invalid_model : :unavailable
  rescue Faraday::Error
    :unavailable
  rescue ActiveRecord::Encryption::Errors::Base
    :credential_error
  end
end
