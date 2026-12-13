module Broadcasts
  class MarketingMessage
    def self.render(broadcast, identity, profile)
      message = EmailMessage.render(broadcast, identity)
      if message.subject.blank? || message.subject.match?(/[[:cntrl:]]/) || message.text.blank?
        raise ContactText::Invalid, "Invalid marketing message"
      end

      token = TopicUnsubscribe.issue(identity, topic: broadcast.topic)
      path = Rails.application.routes.url_helpers.unsubscribe_path(token: token)
      url = profile.fetch("public_origin") + path
      postal = profile.fetch("postal_address")
      text = "#{message.text.rstrip}\n\n#{postal}\nUnsubscribe: #{url}"
      body = { text: { data: text, charset: "UTF-8" } }
      if message.html
        footer = %(<p style="text-align:center;font:14px sans-serif">#{ERB::Util.html_escape(postal)}<br><a href="#{ERB::Util.html_escape(url)}">Unsubscribe</a></p>)
        html = message.html.sub(%r{</body>}i) { |tag| footer + tag }
        raise ContactText::Invalid, "Missing email footer" if html == message.html
        body[:html] = { data: html, charset: "UTF-8" }
      end

      { subject: { data: message.subject, charset: "UTF-8" }, body: body, headers: [
        { name: "List-Unsubscribe", value: "<#{url}>" },
        { name: "List-Unsubscribe-Post", value: "List-Unsubscribe=One-Click" }
      ] }
    end
  end
end
