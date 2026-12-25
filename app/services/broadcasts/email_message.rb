module Broadcasts
  class EmailMessage < Data.define(:subject, :text, :html)
    def content_error
      return :invalid_subject if subject.blank? || subject.match?(/[[:cntrl:]]/)
      :missing_text if text.blank?
    end

    def self.render(broadcast, identity)
      Template.new(broadcast).render(identity)
    end

    class Template
      def initialize(broadcast, review: false)
        @review = review
        @subject = ContactText.new(broadcast.subject)
        @source = broadcast.body_markdown
        @studio = broadcast.email_format == "studio_letter"
      end

      def fields
        @subject.fields | body.fields
      end

      def render(identity)
        subject = @subject.render(identity)
        parts = @fixed_body || render_body(identity)
        # Only reuse a body when the audience scan has checked its fields.
        @fixed_body = parts if @body && @body.fields.empty?
        EmailMessage.new(subject: subject, **parts)
      end

      private

      def body
        @body ||= ContactText.new(@source)
      end

      def render_body(identity)
        return { text: body.render(identity), html: nil } unless @studio

        letter = if @review && body.fields.any?
          @letter ||= ReviewLetter.new(@source, body.fields)
          @letter.render(identity)
        else
          StudioLetter.render(@source, identity)
        end
        { text: letter.text, html: letter.html }
      end
    end
  end
end
