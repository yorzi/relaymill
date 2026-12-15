require "liquid"

module Broadcasts
  class ContactText
    class Invalid < StandardError; end

    FIELDS = %w[name email locale].freeze
    ENVIRONMENT = Liquid::Environment.build(tags: {}, error_mode: :strict2) do |env|
      env.default_resource_limits = { render_length_limit: 512_000 }
    end

    attr_reader :fields

    def initialize(source)
      @template = Liquid::Template.parse(source.to_s, environment: ENVIRONMENT)
      @fields = @template.root.nodelist.grep(Liquid::Variable).map do |node|
        lookup = node.name
        unless node.filters.empty? && lookup.is_a?(Liquid::VariableLookup) && lookup.name == "contact" &&
            lookup.lookups.one? && FIELDS.include?(lookup.lookups.first)
          raise Invalid, I18n.t("broadcast_error.personalize")
        end
        lookup.lookups.first
      end.uniq
    rescue Liquid::Error => error
      raise Invalid, (I18n.locale == :en ? error.message : I18n.t("broadcast_error.syntax"))
    end

    def self.values_for(identity, fields)
      fields.to_h do |key|
        value = key == "email" ? identity.address : identity.contact.public_send(key)
        raise Invalid, I18n.t("broadcast_error.missing", key: key) if value.blank?
        [ key, value ]
      end
    end

    def render(identity)
      render_with(self.class.values_for(identity, fields))
    end

    def render_with(values)
      @template.render!({ "contact" => values }, strict_variables: true, strict_filters: true)
    rescue Liquid::Error => error
      raise Invalid, (I18n.locale == :en ? error.message : I18n.t("broadcast_error.syntax"))
    end
  end
end
