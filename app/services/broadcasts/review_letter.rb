# frozen_string_literal: true

module Broadcasts
  # A single synchronous review owns this document. Inline the author's
  # formatting once, then refill its text nodes from the original markers.
  # Previews and actual deliveries always use StudioLetter directly.
  class ReviewLetter
    StandIn = Data.define(:name, :locale, :address) do
      def contact = self
    end
    private_constant :StandIn

    def initialize(source, fields)
      @source, @fields = source, fields
      prefix = "RMR#{SecureRandom.hex(16)}"
      @markers = fields.to_h { |field| [ field, "#{prefix}#{field}END" ] }
      @pattern = Regexp.union(@markers.values)
      example = StandIn.new(@markers["name"], @markers["locale"], @markers["email"])
      parts = StudioLetter.render(source, example)
      mail = Premailer.new(parts.html, with_html_string: true, adapter: :nokogiri, preserve_styles: true)
      return unless mail.to_s == parts.html && mail.to_plain_text == parts.text

      # If reparsing changed either part or a slot is outside ordinary text,
      # use the same independent render as delivery for the whole review.
      @nodes = mail.doc.xpath("//body//text()").filter_map do |node|
        text = node.content
        [ node, text ] if text.match?(@pattern) && StudioLetter::ALLOWED_TAGS.include?(node.parent.name)
      end
      slots = @nodes.sum { |_, text| text.scan(@pattern).size }
      @mail = mail if slots.positive? && slots == parts.html.scan(@pattern).size
    end

    def render(identity)
      return StudioLetter.render(@source, identity) unless @mail

      values = ContactText.values_for(identity, @fields)
      return StudioLetter.render(@source, identity) if values.values.any? { |value| value.match?(/[[:cntrl:]]/) }

      replacements = @markers.to_h { |field, marker| [ marker, values.fetch(field) ] }
      begin
        @nodes.each { |node, text| node.content = text.gsub(@pattern, replacements) }
        StudioLetter::Parts.new(html: @mail.to_s, text: @mail.to_plain_text)
      ensure
        @nodes.each { |node, text| node.content = text }
      end
    end
  end
end
