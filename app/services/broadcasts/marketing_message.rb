module Broadcasts
  class MarketingMessage
    def self.render(broadcast, identity, profile, unsubscribe_token:, reference:, consent:)
      message = EmailMessage.render(broadcast, identity)
      if message.subject.blank? || message.subject.match?(/[[:cntrl:]]/) || message.text.blank?
        raise ContactText::Invalid, "Invalid marketing message"
      end

      path = Rails.application.routes.url_helpers.unsubscribe_path(token: unsubscribe_token)
      url = profile.fetch("public_origin") + path
      postal = profile.fetch("postal_address")
      text = "#{message.text.rstrip}\n\n#{postal}\nUnsubscribe: #{url}"
      body = { text: { data: text, charset: "UTF-8" } }
      if message.html
        footer = %(<p style="text-align:center;font:14px sans-serif;overflow-wrap:anywhere;word-break:break-word">#{ERB::Util.html_escape(postal)}<br><a href="#{ERB::Util.html_escape(url)}">Unsubscribe</a></p>)
        html = Engagement.instrument(message.html, broadcast: broadcast, reference: reference, consent: consent,
          origin: profile.fetch("public_origin"))
        html = html.sub(%r{</body>}i) { |tag| footer + tag }
        raise ContactText::Invalid, "Missing email footer" unless html.include?(footer)
        body[:html] = { data: html, charset: "UTF-8" }
      end

      { subject: { data: message.subject, charset: "UTF-8" }, body: body, headers: [
        { name: "List-Unsubscribe", value: "<#{url}>" },
        { name: "List-Unsubscribe-Post", value: "List-Unsubscribe=One-Click" }
      ] }
    end
  end
end
