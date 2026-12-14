module Ses
  # Adapter-only input. Never reconstruct an exception from a request, a
  # bounce or an operator assertion. A timeout alone supplies no evidence.
  class ReconcileRejection
    def self.call(account, error)
      return false unless account.provider == "aws_ses" && error.is_a?(Aws::SESV2::Errors::ServiceError)
      code = RelayMill::Senders::AwsSes.rejection_code(error)
      context = error.context
      return false unless code && context.operation_name == :send_email && context.config.region == account.region
      return false unless [ 400, 401, 403, 404, 429 ].include?(context.http_response.status_code)
      request_id = context.http_response.headers["x-amzn-requestid"]
      return false if request_id.blank?

      params = context.params
      tags = params[:email_tags]
      return false unless tags.is_a?(Array) && tags.one? && tags.first[:name] == "relaymill_attempt"
      attempt = DeliveryAttempt.find_by(reference: tags.first[:value])
      return false unless attempt
      delivery = attempt.delivery
      delivery.with_lock do
        attempt.reload
        return false unless delivery.sequence_enrollment_id && delivery.channel_account_id == account.id &&
          delivery.workspace_id == account.workspace_id && delivery.delivery_attempt.id == attempt.id &&
          attempt.outcome == "unknown" && !attempt.provider_message_id && !attempt.topic_arn.empty?
        fields = delivery.sequence_version.intent.fetch("steps").fetch(delivery.sequence_step.position - 1)
        return false unless params[:from_email_address] == fields.dig("sender", "from_address") &&
          params[:configuration_set_name] == fields.dig("profile", "configuration_set") &&
          fields.dig("profile", "topic_arn") == attempt.topic_arn
        addresses = params.dig(:destination, :to_addresses)
        return false unless addresses.is_a?(Array) && addresses.one? && addresses.first.is_a?(String)
        return false unless ChannelIdentity.digest_for(account.workspace_id, "email", addresses.first) == attempt.address_digest

        # Preserve the original inconclusive SDK result and its timestamp.
        notification = "refusal-#{Digest::SHA256.hexdigest(request_id)}"
        event = "not_accepted/#{code}"
        return true if attempt.delivery_receipts.exists?(notification_id: notification, event: event)
        return false unless delivery.status == "unknown" && !attempt.delivery_receipts.exists?

        attempt.delivery_receipts.create!(notification_id: notification, event: event, received_at: Time.current)
        delivery.update!(status: "failed")
        true
      end
    end
  end
end
