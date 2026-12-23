module Broadcasts
  class EmailMessage < Data.define(:subject, :text, :html)
    def content_error
      return :invalid_subject if subject.blank? || subject.match?(/[[:cntrl:]]/)
      :missing_text if text.blank?
    end

    def self.render(broadcast, identity)
      subject = ContactText.new(broadcast.subject).render(identity)
      if broadcast.email_format == "studio_letter"
        letter = StudioLetter.render(broadcast.body_markdown, identity)
        new(subject: subject, text: letter.text, html: letter.html)
      else
        new(subject: subject, text: ContactText.new(broadcast.body_markdown).render(identity), html: nil)
      end
    end
  end
end
