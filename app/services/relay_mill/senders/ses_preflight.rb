module RelayMill
  module Senders
    # Only local status keys and numeric quota data may reach a view.
    class SesPreflight
      EVENTS = %w[SEND DELIVERY BOUNCE COMPLAINT].freeze
      Check = Data.define(:state, :values)

      def initialize(client, account)
        @client = client
        @account = account
        @domain = account.from_address.split("@").last.downcase
        @checks = {}
      end

      def call
        read(:account, :quota) do
          result = @client.get_account
          record(:account, AwsSes.account_state(result))
          check_quota(result.send_quota)
        end

        read(:domain, :dkim, :mail_from) do
          identity = @client.get_email_identity(email_identity: @domain)
          verified = identity.identity_type == "DOMAIN" && identity.verified_for_sending_status == true &&
            identity.verification_status == "SUCCESS"
          record(:domain, verified ? :verified : :verify_domain)
          dkim = identity.dkim_attributes
          record(:dkim, dkim&.signing_enabled == true && dkim.status == "SUCCESS" ? :signing : :check_dkim)
          record(:mail_from, mail_from_state(identity.mail_from_attributes))
        end

        check_feedback(Broadcasts::MarketingProfile.ses_feedback(@account))
        @checks
      end

      private

      def check_quota(quota)
        limit = quota&.max_24_hour_send
        sent = quota&.sent_last_24_hours
        rate = quota&.max_send_rate
        return record(:quota, :unavailable) unless rate&.finite? && rate.positive?
        return record(:quota, :unlimited, rate: rate) if limit == -1
        return record(:quota, :unavailable) unless [ limit, sent ].all? { |n| n&.finite? && n >= 0 }

        remaining = (limit - sent).floor
        return record(:quota, :exhausted) unless remaining.positive?

        record(:quota, :remaining, remaining: remaining, rate: rate)
      end

      def mail_from_state(attributes)
        domain = attributes&.mail_from_domain
        return :check_mail_from unless domain.is_a?(String) && attributes.mail_from_domain_status == "SUCCESS" &&
          domain.downcase.end_with?(".#{@domain}") && URI::MailTo::EMAIL_REGEXP.match?("check@#{domain}")

        case attributes.behavior_on_mx_failure
        when "REJECT_MESSAGE" then :reject
        when "USE_DEFAULT_VALUE" then :fallback
        else :check_mail_from
        end
      end

      def check_feedback(profile)
        return record(:feedback, :unmatched) unless profile

        name = profile.fetch(:configuration_set)
        read(:configuration_set) do
          result = @client.get_configuration_set(configuration_set_name: name)
          enabled = result.configuration_set_name == name && result.sending_options&.sending_enabled == true
          record(:configuration_set, enabled ? :enabled : :check_set)
        end
        read(:events) do
          result = @client.get_configuration_set_event_destinations(configuration_set_name: name)
          events = Array(result.event_destinations).flat_map do |destination|
            next [] unless destination.enabled == true && destination.sns_destination&.topic_arn == profile.fetch(:topic_arn)

            Array(destination.matching_event_types)
          end
          record(:events, (EVENTS - events).empty? ? :covered : :check_events)
        end
      end

      def read(*keys)
        yield
      rescue Aws::SESV2::Errors::ServiceError => error
        state = case error.context.http_response.status_code
        when 401, 403 then :denied
        when 404 then :not_found
        else :unavailable
        end
        keys.each { |key| record(key, state) }
      rescue Seahorse::Client::NetworkingError, Aws::Json::ParseError, JSON::ParserError
        keys.each { |key| record(key, :unavailable) }
      end

      def record(key, state, **values)
        @checks[key] = Check.new(state, values)
      end
    end
  end
end
