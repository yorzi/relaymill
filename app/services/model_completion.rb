require "ruby_llm"

# One workspace preset per call. Callers supply the approved fields and
# interpret the response for their own task.
class ModelCompletion
  class Failed < StandardError; end

  def self.call(setting, instructions:, input:, max_tokens:)
    raise Failed unless setting.model.match?(/\A[a-zA-Z0-9][a-zA-Z0-9._:-]*\z/)

    OutboundCalls.check_transactions!
    config = RubyLLM::Configuration.new
    config.request_timeout = 25
    config.max_retries = 0
    config.log_bodies = false
    messages = [ { role: "user", content: input } ]
    payload = { model: setting.model, max_tokens: max_tokens, messages: messages }
    case setting.provider
    when "openai"
      config.openai_api_base = "https://api.openai.com/v1"
      config.openai_api_key = setting.api_key
      config.openai_project_id = config.openai_organization_id = nil
      messages.unshift(role: "system", content: instructions)
      response = RubyLLM::Providers::OpenAI.new(config).connection.post("chat/completions", payload, idempotent: false)
      text = response.body.dig("choices", 0, "message", "content") if response.body.is_a?(Hash)
    when "anthropic"
      config.anthropic_api_base = "https://api.anthropic.com"
      config.anthropic_api_key = setting.api_key
      response = RubyLLM::Providers::Anthropic.new(config).connection.post("v1/messages", payload.merge(system: instructions), idempotent: false)
      text = response.body.dig("content", 0, "text") if response.body.is_a?(Hash)
    end
    raise Failed unless text.is_a?(String) && response.status == 200
    text
  rescue RubyLLM::Error, ActiveRecord::Encryption::Errors::Base, TypeError, Faraday::Error, JSON::ParserError
    raise Failed
  end
end
