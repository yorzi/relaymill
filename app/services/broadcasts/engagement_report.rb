module Broadcasts
  class EngagementReport
    attr_reader :opened_human, :clicked_human, :opened_raw, :opened_automated, :clicked_raw, :clicked_automated, :top_links

    def initialize(attempts, time, links: true)
      events = EngagementEvent.retained(time).joins(:delivery_attempt).where(delivery_attempt_id: attempts.select(:id))
      opens = events.where(type: "OpenEvent")
      clicks = events.where(type: "ClickEvent").where.not(broadcast_link_id: nil)
      # A human-classified click also counts when the reader blocks images.
      human = opens.or(clicks).where(automated: false)
      @opened_human = human.distinct.count("delivery_attempts.delivery_id")
      @clicked_human = human.where(type: "ClickEvent").distinct.count("delivery_attempts.delivery_id")
      @opened_raw, @opened_automated = totals(opens)
      @clicked_raw, @clicked_automated = totals(clicks)
      return unless links

      leaders = clicks.where(automated: false).group(:broadcast_link_id)
        .order(Arel.sql("COUNT(DISTINCT delivery_attempts.delivery_id) DESC"), :broadcast_link_id).limit(5)
        .distinct.count("delivery_attempts.delivery_id")
      urls = BroadcastLink.where(id: leaders.keys).index_by(&:id)
      @top_links = leaders.filter_map do |id, count|
        destination = urls.fetch(id).verified_destination
        next unless destination

        url = URI.parse(destination)
        [ id, "#{url.host}#{url.path}", count ]
      end
    end

    private

    def totals(events)
      counts = events.group(:automated).count
      [ counts.values.sum, counts.fetch(true, 0) ]
    end
  end
end
