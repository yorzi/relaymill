# frozen_string_literal: true

module RelayMill
  module Channels
    module Campaigns
      Link = Data.define(:label, :path)
      LOCAL_PATH = %r{\A(?:/[a-zA-Z0-9_-]+)+\z}

      Pending = Data.define(:link, :count)
      Summary = Data.define(:items, :incomplete)

      # A count covers only requests visible to this member. A channel can
      # omit an inaccessible queue. Failed reads must not look like zero.
      def self.pending_reviews(membership, locale)
        incomplete = false
        paths = {}
        items = Registry.implementations.uniq.filter_map do |channel|
          next unless channel.respond_to?(:pending_reviews)

          item = channel.pending_reviews(membership, locale)
          next if item.nil?

          unless item.is_a?(Pending) && item.count.is_a?(Integer) && item.count >= 0 &&
              item.link.is_a?(Link) && item.link.label.is_a?(String) && item.link.label.present? &&
              item.link.path.is_a?(String) && item.link.path.match?(%r{\A(?:/[a-zA-Z0-9_-]+)*/workspaces/#{membership.workspace_id}/[a-zA-Z0-9_-]+\?view=pending\z}) &&
              !paths.key?(item.link.path)
            incomplete = true
            next
          end

          paths[item.link.path] = true
          item
        rescue StandardError
          incomplete = true
          Rails.logger.warn("Review count unavailable")
          nil
        end
        Summary.new(items, incomplete)
      end

      def self.links(membership, locale)
        return [] unless membership

        Registry.implementations.filter_map do |channel|
          next unless channel.respond_to?(:campaign_link)

          link = channel.campaign_link(membership.workspace_id, locale)
          next unless link.is_a?(Link) && link.label.is_a?(String) && link.label.present? &&
            link.path.is_a?(String) && LOCAL_PATH.match?(link.path)

          link
        rescue StandardError
          Rails.logger.warn("Channel navigation unavailable")
          nil
        end
      end

      def self.dispatch_due(now)
        Registry.implementations.each do |channel|
          break if Broadcasts.dispatch_paused?
          next unless channel.respond_to?(:dispatch_campaigns_due)

          channel.dispatch_campaigns_due(now)
        rescue StandardError
          Rails.logger.warn("Channel schedule unavailable")
        end
      end
    end
  end
end
