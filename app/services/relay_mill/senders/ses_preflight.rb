module RelayMill
  module Senders
    # Only local status keys, required event names and numeric quota data may reach a view.
    class SesPreflight
      EVENTS = %w[SEND DELIVERY BOUNCE COMPLAINT].freeze
      Check = Data.define(:state, :values)
      PublicIdentity = Data.define(:domain, :region, :mail_from_domain, :dkim_targets)

      class Paused < StandardError; end
      class Stale < StandardError; end

      def initialize(client, account, revision:)
        @revision = revision
        @client = client
        @account = account
        @domain = account.from_address.split("@").last.downcase
        @checks = {}
      end

      # A request already in flight may finish. Recheck before each read and
      # before returning any findings, even when the provider reported an error.
      def verify_channel!
        raise Paused if Broadcasts.dispatch_paused?
        raise Stale unless @account.reload.updated_at.utc.iso8601(6) == @revision
      rescue ActiveRecord::RecordNotFound
        raise Stale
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

      def public_identity
        provider_read do
          identity = @client.get_email_identity(email_identity: @domain)
          next :incomplete unless identity.identity_type == "DOMAIN"

          targets = easy_dkim_targets(identity.dkim_attributes)
          envelope = child_domain(identity.mail_from_attributes)
          next :incomplete unless targets && envelope

          PublicIdentity.new(@domain, @account.region, envelope, targets)
        end
      end

      private

      def easy_dkim_targets(dkim)
        return unless dkim&.signing_attributes_origin == "AWS_SES"

        zone = dkim.signing_hosted_zone
        return unless zone.is_a?(String)
        zone = zone.downcase.delete_suffix(".")
        return unless zone.end_with?(".amazonses.com") && zone.split(".").include?("dkim")

        tokens = dkim.tokens
        return unless tokens.is_a?(Array) && tokens.size == 3 &&
          tokens.all? { |token| token.is_a?(String) && token.match?(/\A[a-z0-9]{1,63}\z/i) }

        targets = tokens.map(&:downcase).to_h { |token| [ token, "#{token}.#{zone}" ] }
        return unless targets.size == 3 && targets.values.all? { |name| name.bytesize <= 253 && URI::MailTo::EMAIL_REGEXP.match?("check@#{name}") }

        targets
      end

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

      def child_domain(attributes)
        domain = attributes&.mail_from_domain
        return unless domain.is_a?(String)

        domain = domain.downcase.delete_suffix(".")
        domain if domain.bytesize <= 253 && domain.end_with?(".#{@domain}") && URI::MailTo::EMAIL_REGEXP.match?("check@#{domain}")
      end

      def mail_from_state(attributes)
        return :check_mail_from unless attributes&.mail_from_domain_status == "SUCCESS" && child_domain(attributes)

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
          destinations = result.event_destinations
          next :unavailable unless destinations.is_a?(Array)

          routes = destinations.select { |destination| destination.sns_destination&.topic_arn == profile.fetch(:topic_arn) }
          next :unavailable if routes.any? { |route| route.enabled.nil? }
          enabled = routes.select { |route| route.enabled == true }
          next :unavailable unless enabled.all? { |route| route.matching_event_types.is_a?(Array) }

          events = enabled.flat_map(&:matching_event_types)
          missing = EVENTS - events
          if missing.empty?
            record(:events, :covered)
          else
            record(:events, :check_events, missing: missing)
          end
        end
      end

      def read(*keys)
        result = provider_read { yield }
        keys.each { |key| record(key, result) } if result.is_a?(Symbol)
      end

      def provider_read
        verify_channel!
        yield
      rescue Aws::SESV2::Errors::ServiceError => error
        case error.context.http_response.status_code
        when 401, 403 then :denied
        when 404 then :not_found
        else :unavailable
        end
      rescue Seahorse::Client::NetworkingError, Ses::ResponseGuard::Invalid, Aws::Json::ParseError, JSON::ParserError
        :unavailable
      end

      def record(key, state, **values)
        @checks[key] = Check.new(state, values)
      end
    end
  end
end
