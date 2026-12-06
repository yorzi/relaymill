# frozen_string_literal: true

# Provider calls must run between transactions. The caller persists the outcome
# in a new transaction after the provider returns.
class OutboundCalls
  class OpenTransaction < StandardError; end

  def self.deliver(sender:, payload:)
    check_transactions!
    sender.deliver(payload)
  end

  def self.generate(client:, prompt:)
    check_transactions!
    client.generate(prompt)
  end

  def self.check_transactions!
    ActiveRecord::Base.connection_handler.connection_pool_list(:all).each do |pool|
      connection = pool.active_connection
      if connection && connection.open_transactions.positive?
        raise OpenTransaction, "Outbound call attempted in a transaction on #{pool.db_config.name}"
      end
    end
  end
  private_class_method :check_transactions!
end
