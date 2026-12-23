require "mail"
require "open3"

module SyntheticMailbox
  # SES receives structured fields. Reconstruct a test message from the
  # intercepted SDK request, without using the application's SMTP encoder.
  def self.from_ses(payload)
    content = payload.fetch("Content").fetch("Simple")
    mail = Mail.new
    mail.from = payload.fetch("FromEmailAddress")
    mail.to = payload.fetch("Destination").fetch("ToAddresses")
    mail.subject = content.fetch("Subject").fetch("Data")
    content.fetch("Headers").each { |header| mail[header.fetch("Name")] = header.fetch("Value") }
    body = content.fetch("Body")
    mail.text_part = part("text/plain", body.fetch("Text"))
    mail.html_part = part("text/html", body.fetch("Html"))
    mail.encoded
  end

  def self.part(type, content)
    Mail::Part.new(content_type: "#{type}; charset=#{content.fetch("Charset")}", body: content.fetch("Data"))
  end
  private_class_method :part

  # Keep message bytes off disk and out of assertion diagnostics.
  def self.check_one_click!(message, kind)
    checker = File.expand_path("../../tools/verify-message/check-smtp.mjs", __dir__)
    output, error, status = Open3.capture3("node", checker, kind, stdin_data: message, binmode: true)
    raise "Unexpected offline receiver result" unless status.success? && error.empty? && output == "PASS #{kind}\n"

    true
  end
end
