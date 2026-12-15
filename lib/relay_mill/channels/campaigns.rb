# frozen_string_literal: true

module RelayMill
  module Channels
    module Campaigns
      Link = Data.define(:label, :path)
      LOCAL_PATH = %r{\A(?:/[a-zA-Z0-9_-]+)+\z}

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
