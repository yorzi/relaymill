require "aws-sdk-sesv2"

module RelayMill
  module Senders
    class AwsSes
      def self.submit_marketing(account:, payload:)
        client = client_for(account)
        return [ "failed", nil ] unless client

        response = client.send_email(payload)
        message_id = response.message_id if Ses::Receipt.valid_message_id?(response.message_id)
        [ message_id ? "provider_accepted" : "unknown", message_id ]
      rescue ActiveRecord::Encryption::Errors::Base, KeyError
        [ "failed", nil ]
      rescue Seahorse::Client::NetworkingError, Ses::ResponseGuard::Invalid
        [ "unknown", nil ]
      rescue Aws::SESV2::Errors::ServiceError => error
        code = error.context.http_response.status_code
        return [ "unknown", nil ] unless Ses::ResponseGuard::REJECTIONS.include?(code)

        # Only persist known SDK types. Never use an HTTP status alone as
        # authorization evidence or retain text returned by the provider.
        [ "failed", nil, rejection_code(error) ]
      end

      def self.rejection_code(error)
        status = error.context.http_response.status_code
        case error
        when Aws::SESV2::Errors::MessageRejected then "MessageRejected" if status == 400
        when Aws::SESV2::Errors::TooManyRequestsException then "TooManyRequestsException" if status == 429
        when Aws::SESV2::Errors::SendingPausedException then "SendingPausedException" if status == 400
        end
      end

      def self.setup_test(account:, user:)
        test_message(account: account, user: user, subject: "RelayMill channel test",
          text: "You requested a test of your workspace email channel.")
      end

      def self.test_message(account:, user:, subject:, text:, html: nil)
        return :paused if Broadcasts.dispatch_paused?

        client = client_for(account)
        return :configuration unless client

        body = { text: { data: text, charset: "UTF-8" } }
        body[:html] = { data: html, charset: "UTF-8" } if html
        response = client.send_email(from_email_address: account.from_address,
          destination: { to_addresses: [ user.email_address ] },
          content: { simple: { subject: { data: subject, charset: "UTF-8" }, body: body } })
        Ses::Receipt.valid_message_id?(response.message_id) ? :accepted : :unknown
      rescue ActiveRecord::Encryption::Errors::Base, KeyError
        :configuration
      rescue Seahorse::Client::NetworkingError, Ses::ResponseGuard::Invalid
        :unknown
      rescue Aws::SESV2::Errors::ServiceError => error
        Ses::ResponseGuard::REJECTIONS.include?(error.context.http_response.status_code) ? :rejected : :unknown
      end

      def self.account_status(account:)
        client = client_for(account)
        return :configuration unless client

        account_state(client.get_account)
      rescue ActiveRecord::Encryption::Errors::Base, KeyError
        :configuration
      rescue Seahorse::Client::NetworkingError, Ses::ResponseGuard::Invalid
        :unavailable
      rescue Aws::SESV2::Errors::ServiceError => error
        [ 401, 403 ].include?(error.context.http_response.status_code) ? :denied : :unavailable
      end

      def self.account_state(result)
        return :disabled if result.sending_enabled == false
        return :unavailable unless result.sending_enabled == true

        case result.production_access_enabled
        when true then :production
        when false then :sandbox
        else :unavailable
        end
      end

      def self.preflight(account:, revision:)
        inspect_channel(account, revision, &:call)
      end

      # Extensions can compare public DNS records without access to the
      # signed request, SDK client or other identity attributes.
      def self.public_identity(account:, revision:)
        inspect_channel(account, revision, &:public_identity)
      end

      def self.inspect_channel(account, revision)
        return :paused if Broadcasts.dispatch_paused?
        return :stale unless revision == account.updated_at.utc.iso8601(6)

        client = client_for(account, open_timeout: 2, read_timeout: 3)
        return :configuration unless client

        inspection = SesPreflight.new(client, account, revision:)
        report = yield inspection
        inspection.verify_channel!
        report
      rescue SesPreflight::Paused
        :paused
      rescue SesPreflight::Stale
        :stale
      rescue ActiveRecord::Encryption::Errors::Base, KeyError
        :configuration
      end
      private_class_method :inspect_channel

      def self.client_for(account, open_timeout: 10, read_timeout: 20)
        return nil unless account.provider == "aws_ses" && ChannelAccount::SES_REGIONS.include?(account.region)

        OutboundCalls.check_transactions!
        keys = account.credentials
        client = Aws::SESV2::Client.new(region: account.region, endpoint: "https://email.#{account.region}.amazonaws.com",
          credentials: Aws::Credentials.new(keys.fetch("access_key_id"), keys.fetch("secret_access_key")),
          http_open_timeout: open_timeout, http_read_timeout: read_timeout, retry_mode: "standard", max_attempts: 1)
        client.handlers.add(Ses::ResponseGuard, step: :sign, priority: 0)
        client
      end
      private_class_method :client_for
    end
  end
end
