# frozen_string_literal: true

module RelayMill
  module Connectors
    # Only installed adapters supply evidence. Forms and queued work carry
    # opaque references, never recipient identities or proof of payment.
    module Orders
      TOPICS = { "order_paid" => "order.paid", "checkout_expired" => "checkout.expired" }.freeze
      Source = Data.define(:workspace_id, :key, :revision, :label) do
        def topic = "order_paid"
      end
      class ExpiredSource < Source
        def topic = "checkout_expired"
      end

      Event = Data.define(:workspace_id, :key, :revision, :reference, :occurred_at,
        :contact_id, :channel_identity_id, :address_version, :address_digest) do
        def topic = "order_paid"
      end
      class ExpiredEvent < Event
        def topic = "checkout_expired"
      end

      def self.adapters
        Registry.implementations.select { |adapter| adapter.respond_to?(:order_sources) }
      end

      def self.sources(workspace_id)
        adapters.flat_map { |adapter| adapter.order_sources(workspace_id) }.select do |source|
          source.is_a?(Source) && source.workspace_id == workspace_id &&
            source.key.is_a?(String) && source.key.match?(/\A[a-z_]+\/[a-zA-Z0-9_-]{1,96}\z/) &&
            source.revision.present? && source.label.present? && TOPICS.key?(source.topic)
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
        lookup = source.topic == "checkout_expired" ? :expired_checkout : :paid_order
        return unless adapter.respond_to?(lookup)

        order = adapter.public_send(lookup, workspace_id, key, reference)
        return unless order.is_a?(Event) && order.topic == source.topic && order.workspace_id == workspace_id && order.key == key &&
          order.revision == source.revision && order.reference == reference && order.address_digest.present?

        order
      rescue KeyError
        nil
      end

      def self.settings_links(workspace_id)
        paths_for(:order_settings_path, workspace_id)
      end

      def self.lookup_links(workspace_id)
        paths_for(:order_lookup_path, workspace_id)
      end

      def self.paths_for(route, workspace_id)
        adapters.filter_map do |adapter|
          next unless adapter.respond_to?(route)

          path = adapter.public_send(route, workspace_id)
          path if path.is_a?(String) && path.match?(%r{\A(?:/[a-zA-Z0-9_-]+)+\z})
        end
      end
      private_class_method :paths_for
    end
  end
end
