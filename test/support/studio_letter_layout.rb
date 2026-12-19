# Emit a synthetic message for the offline browser check. No sender, database records or real recipients.
abort "Use RAILS_ENV=test" unless Rails.env.test?

letter = Data.define(:email_format, :subject, :body_markdown)
reader = Data.define(:address).new("reader@example.test")
profile = { "postal_address" => "Studio " + "A" * 155, "public_origin" => "https://example.test" }
source = <<~MARKDOWN
  ## 工作记录 · Studio notes
  {{ contact.email }}

  ~~~
  sample = "#{ "x" * 120 }"
    keep indentation
  ~~~

  [#{ "L" * 120 }](https://example.test/notes)
MARKDOWN
message = Broadcasts::MarketingMessage.render(letter.new("studio_letter", "Example", source), reader, profile,
  unsubscribe_token: "sample", reference: "sample", consent: nil)
puts JSON.generate(message)
