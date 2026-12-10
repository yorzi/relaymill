require "commonmarker"
require "premailer"

module Broadcasts
  class StudioLetter
    TEMPLATE = Rails.root.join("app/email_templates/studio_letter.html").read.freeze
    REVISION = Digest::SHA256.hexdigest([ TEMPLATE, File.read(__FILE__), Commonmarker::VERSION, Premailer::VERSION ].join("\0"))
    ALLOWED_TAGS = %w[p br h1 h2 h3 h4 h5 h6 strong em del ul ol li blockquote pre code hr a].freeze
    Parts = Data.define(:html, :text)

    def self.render(source, identity)
      template = ContactText.new(source)
      values = ContactText.values_for(identity, template.fields)
      # Parse author formatting first. Insert recipient values only into text nodes.
      prefix = "RML#{SecureRandom.hex(16)}"
      markers = values.keys.to_h { |field| [ field, "#{prefix}#{field}END" ] }
      markdown = template.render_with(markers)
      html = Commonmarker.to_html(markdown, options: { render: { unsafe: false }, extension: { header_ids: nil } }, plugins: { syntax_highlighter: nil })
      safe = Rails::HTML5::SafeListSanitizer.new.sanitize(html, tags: ALLOWED_TAGS, attributes: [ "href" ])
      body = Nokogiri::HTML5.fragment(safe)
      body.css("a").each do |link|
        href = link["href"].to_s
        link.remove_attribute("href") unless href.match?(%r{\Ahttps?://}i) && !href.include?(prefix)
      end
      if markers.any?
        replacements = markers.to_h { |field, marker| [ marker, values.fetch(field) ] }
        pattern = Regexp.union(replacements.keys)
        body.xpath(".//text()").each { |node| node.content = node.content.gsub(pattern, replacements) }
      end
      document = TEMPLATE.sub("RELAYMILL_LETTER_CONTENT") { body.to_html }
      mail = Premailer.new(document, with_html_string: true, adapter: :nokogiri)
      Parts.new(html: mail.to_inline_css, text: mail.to_plain_text)
    end
  end
end
