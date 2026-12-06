require "aws-sdk-sesv2"

module RelayMill
  module Senders
    class AwsSes
      def self.setup_test(account:, user:)
        return :configuration unless account.provider == "aws_ses" && ChannelAccount::SES_REGIONS.include?(account.region)

        OutboundCalls.check_transactions!
        keys = account.credentials
        client = Aws::SESV2::Client.new(region: account.region, endpoint: "https://email.#{account.region}.amazonaws.com",
          credentials: Aws::Credentials.new(keys.fetch("access_key_id"), keys.fetch("secret_access_key")),
          http_open_timeout: 10, http_read_timeout: 20, retry_mode: "standard", max_attempts: 1)
        response = client.send_email(from_email_address: account.from_address,
          destination: { to_addresses: [ user.email_address ] },
          content: { simple: { subject: { data: "RelayMill channel test" },
            body: { text: { data: "You requested a test of your workspace email channel." } } } })
        response.message_id.present? ? :accepted : :unknown
      rescue ActiveRecord::Encryption::Errors::Base, KeyError
        :configuration
      rescue Seahorse::Client::NetworkingError
        :unknown
      rescue Aws::SESV2::Errors::ServiceError => error
        error.context.http_response.status_code.between?(400, 499) ? :rejected : :unknown
      end
    end
  end
end
