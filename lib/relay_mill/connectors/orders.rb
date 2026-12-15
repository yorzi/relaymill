# frozen_string_literal: true

module RelayMill
  module Connectors
    # Only installed adapters supply evidence. Forms and queued work carry
    # opaque references, never recipient identities or proof of payment.
    module Orders
      Source = Data.define(:workspace_id, :key, :revision, :label)
      Event = Data.define(:workspace_id, :key, :revision, :reference, :occurred_at,
        :contact_id, :channel_identity_id, :address_version, :address_digest)

      def self.adapters
        Registry.implementations.select { |adapter| adapter.respond_to?(:order_sources) }
      end

      def self.sources(workspace_id)
        adapters.flat_map { |adapter| adapter.order_sources(workspace_id) }.select do |source|
          source.is_a?(Source) && source.workspace_id == workspace_id &&
            source.key.is_a?(String) && source.key.match?(/\A[a-z_]+\/[a-zA-Z0-9_-]{1,96}\z/) &&
            source.revision.present? && source.label.present?
        end
      end

      def self.find(workspace_id, key)
        sources(workspace_id).find { |source| source.key == key }
      end

      def self.event(workspace_id, key, reference)
        return unless reference.is_a?(String) && reference.match?(/\A[a-f0-9]{32}\z/)

        source = find(workspace_id, key)
        return unless source

        adapter = Registry.fetch(source.key.split("/").first)
        return unless adapter.respond_to?(:paid_order)

        order = adapter.paid_order(workspace_id, key, reference)
        return unless order.is_a?(Event) && order.workspace_id == workspace_id && order.key == key &&
          order.revision == source.revision && order.reference == reference && order.address_digest.present?

        order
      rescue KeyError
        nil
      end

      def self.settings_links(workspace_id)
        adapters.filter_map do |adapter|
          next unless adapter.respond_to?(:order_settings_path)

          path = adapter.order_settings_path(workspace_id)
          path if path.is_a?(String) && path.match?(%r{\A(?:/[a-zA-Z0-9_-]+)+\z})
        end
      end
    end
  end
end
