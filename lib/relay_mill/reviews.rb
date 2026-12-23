# frozen_string_literal: true

module RelayMill
  module Reviews
    Registry = ExtensionRegistry.new
    DecisionRules = ExtensionRegistry.new

    # Registered by trusted extensions at boot. Failure to establish a rule
    # cannot allow the submitter to act as an independent reviewer.
    def self.separate_reviewer?(workspace_id)
      DecisionRules.implementations.any? do |rule|
        !rule.separate_reviewer?(workspace_id).equal?(false)
      end
    rescue StandardError
      Rails.logger.warn("Review policy unavailable")
      true
    end

    Event = Data.define(:kind, :request_id, :stage)

    def self.requested(kind, id)
      publish(Event.new(kind:, request_id: id, stage: :requested))
    end

    def self.processed(broadcast_id, id)
      publish(Event.new(kind: :broadcast, request_id: id, stage: :processed)) do
        !Delivery.exists?(broadcast_id: broadcast_id, status: %w[claiming unknown])
      end
    end

    # Post-commit hints can overlap. Extensions must re-read the request and
    # deduplicate their work. A faulty listener cannot undo a human decision.
    def self.publish(event)
      listeners = Registry.implementations
      return if listeners.empty?
      return if block_given? && !yield

      listeners.each do |listener|
        listener.call(event)
      rescue StandardError
        Rails.logger.warn("Review listener failed")
      end
    rescue StandardError
      Rails.logger.warn("Review event unavailable")
    end
    private_class_method :publish
  end
end
