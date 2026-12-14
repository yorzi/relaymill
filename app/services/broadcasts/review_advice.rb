module Broadcasts
  class ReviewAdvice
    class Failed < StandardError; end

    # Only local, translated text can be shown. The model compares the series,
    # chooses the evidence to highlight and prioritizes relevant next steps.
    ACTIONS = {
      "provider_accepted" => %w[check_acceptance compare_sender],
      "delivered" => %w[check_receipts allow_feedback_time],
      "bounced" => %w[inspect_signup_sources verify_suppressions],
      "complained" => %w[audit_consent check_expectations],
      "failed" => %w[inspect_refusals],
      "unknown" => %w[hold_uncertain],
      "unsubscribed" => %w[review_frequency review_topic_fit],
      "opened_automated" => %w[inspect_image_proxies],
      "clicked_automated" => %w[separate_scanner_clicks]
    }.freeze
    INSTRUCTIONS = <<~TEXT.freeze
      Compare the current email broadcast to the last three to five, newest first.
      Prioritize one to three useful follow-up checks for this operator. Focus on
      unconfirmed attempts, complaints, bounces or changes in rates per distinct
      attempted delivery. Pool prior counts only where that metric is supported.
      Counts can overlap. Null means unavailable. Provider acceptance does not
      prove delivery or inbox placement. Human counts are estimates from retained
      consented events. For automated images and clicks compare the share
      of corresponding raw requests, never a share of people.
      Choose from the supplied options. Return ONLY a JSON array of action ID
      strings in priority order, at most one per metric. Do not add prose or tools.
    TEXT

    def self.call(member:, broadcast_id:, revision:)
      review = PostSendReview.load(member.reload, broadcast_id)
      raise PostSendReview::Unavailable unless review.available? && review.revision == revision

      options = ACTIONS.select do |metric, _|
        value = review.current.counts.fetch(metric)
        value && (value.positive? || %w[provider_accepted delivered].include?(metric))
      end
      input = JSON.generate(review.aggregates.merge(options: options))
      output = ModelCompletion.call(review.setting, instructions: INSTRUCTIONS, input: input, max_tokens: 150)
      raise Failed if output.bytesize > 2048

      actions = JSON.parse(output)
      raise Failed unless actions.is_a?(Array) && actions.size.between?(1, 3)
      metrics = actions.map { |action| options.find { |_, ids| ids.include?(action) }&.first }
      raise Failed if metrics.include?(nil) || metrics.uniq.size != metrics.size

      { "key" => review.result_key, "actions" => metrics.zip(actions) }
    rescue ModelCompletion::Failed, JSON::ParserError
      raise Failed
    end
  end
end
