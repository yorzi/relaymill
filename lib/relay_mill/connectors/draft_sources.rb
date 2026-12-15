# frozen_string_literal: true

module RelayMill
  module Connectors
    module DraftSources
      Link = Data.define(:label, :path)
      Material = Data.define(:workspace_id, :title, :brief, :revision)
      REFERENCE = /\A[a-zA-Z0-9_-]{1,96}\z/

      def self.links(membership, locale)
        return [] unless writable?(membership)

        Registry.implementations.filter_map do |connector|
          next unless connector.respond_to?(:draft_source_link)

          link = connector.draft_source_link(membership.workspace_id, locale)
          next unless link.is_a?(Link) && link.label.is_a?(String) && link.label.present? &&
            link.path.is_a?(String) && link.path.match?(%r{\A(?:/[a-zA-Z0-9_-]+)+\z})

          link
        rescue StandardError
          Rails.logger.warn("Draft source navigation unavailable")
          nil
        end
      end

      def self.find(membership, connector, reference)
        return unless writable?(membership)
        return unless [ connector, reference ].all? { |value| value.is_a?(String) && REFERENCE.match?(value) }

        source = Registry.fetch(connector)
        return unless source.respond_to?(:draft_material)

        material = source.draft_material(membership.workspace_id, reference)
        return unless material.is_a?(Material) && material.workspace_id == membership.workspace_id &&
          material.title.is_a?(String) && material.brief.is_a?(String) &&
          material.revision.is_a?(String) && REFERENCE.match?(material.revision)

        material
      rescue KeyError, ActiveRecord::RecordNotFound
        nil
      end

      def self.writable?(membership)
        membership && %w[admin editor].include?(membership.role)
      end
      private_class_method :writable?
    end
  end
end
