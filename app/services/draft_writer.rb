require "ruby_llm"

class DraftWriter
  class Failed < StandardError; end

  def self.call(setting, language:, brief:)
    raise Failed unless brief.is_a?(String) && brief.strip.length.between?(1, 4000)
    raise Failed unless %w[en zh-CN].include?(language) && setting.model.match?(/\A[a-zA-Z0-9][a-zA-Z0-9._:-]*\z/)

    OutboundCalls.check_transactions!
    config = RubyLLM::Configuration.new
    config.request_timeout = 25
    config.max_retries = 0
    config.log_bodies = false
    prompt = "Write an email in #{language}. Use only the supplied facts. Return just a subject on line one, then a Markdown body. Do not add a footer."
    messages = [ { role: "user", content: brief } ]
    payload = { model: setting.model, max_tokens: 1200, messages: messages }
    case setting.provider
    when "openai"
      config.openai_api_base = "https://api.openai.com/v1"
      config.openai_api_key = setting.api_key
      config.openai_project_id = config.openai_organization_id = nil
      messages.unshift(role: "system", content: prompt)
      response = RubyLLM::Providers::OpenAI.new(config).connection.post("chat/completions", payload, idempotent: false)
      text = response.body.dig("choices", 0, "message", "content") if response.body.is_a?(Hash)
    when "anthropic"
      config.anthropic_api_base = "https://api.anthropic.com"
      config.anthropic_api_key = setting.api_key
      response = RubyLLM::Providers::Anthropic.new(config).connection.post("v1/messages", payload.merge(system: prompt), idempotent: false)
      text = response.body.dig("content", 0, "text") if response.body.is_a?(Hash)
    end
    raise Failed unless text.is_a?(String)

    subject, body = text.strip.split(/\r?\n/, 2)
    raise Failed if subject.blank? || body.blank?
    { subject: subject, body_markdown: body.strip }
  rescue RubyLLM::Error, ActiveRecord::Encryption::Errors::Base, TypeError
    raise Failed
  end
end
