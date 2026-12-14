class DraftWriter
  class Failed < StandardError; end

  def self.call(setting, language:, brief:)
    raise Failed unless brief.is_a?(String) && brief.strip.length.between?(1, 4000)
    raise Failed unless %w[en zh-CN].include?(language)

    prompt = "Write an email in #{language}. Use only the supplied facts. Return just a subject on line one, then a Markdown body. Do not add a footer."
    text = ModelCompletion.call(setting, instructions: prompt, input: brief, max_tokens: 1200)
    subject, body = text.strip.split(/\r?\n/, 2)
    raise Failed if subject.blank? || body.blank?
    { subject: subject, body_markdown: body.strip }
  rescue ModelCompletion::Failed
    raise Failed
  end
end
