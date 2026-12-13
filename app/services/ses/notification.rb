require "openssl"
require "base64"

module Ses
  class Notification
    FIELDS = %w[Message MessageId Subject Timestamp TopicArn Type].freeze

    def self.verify(body, account)
      config = Broadcasts::MarketingProfile.settings(account)
      return unless config && config[:workspace_id] == account.workspace_id
      envelope = JSON.parse(body, max_nesting: 5, allow_duplicate_key: false)
      return unless envelope.is_a?(Hash) && envelope["Type"] == "Notification" && envelope["SignatureVersion"] == "2"
      return unless envelope["TopicArn"].present? && envelope["TopicArn"] == config[:topic_arn]
      fields = envelope.key?("Subject") ? FIELDS : FIELDS - [ "Subject" ]
      return unless fields.all? { |key| envelope[key].is_a?(String) }
      return unless envelope["MessageId"].match?(/\A[a-zA-Z0-9_-]{1,128}\z/)

      certificate = signing_certificate(envelope.fetch("SigningCertURL"), account.region, config)
      return unless certificate
      signed = fields.map { |key| "#{key}\n#{envelope[key]}\n" }.join
      signature = Base64.strict_decode64(envelope.fetch("Signature"))
      return unless certificate.public_key.verify("SHA256", signature, signed)

      event = JSON.parse(envelope["Message"], max_nesting: 16, allow_duplicate_key: false)
      return unless event.is_a?(Hash)

      new(account, envelope["TopicArn"], envelope["MessageId"], event)
    rescue JSON::ParserError, KeyError, ArgumentError, TypeError, OpenSSL::OpenSSLError
      nil
    end

    def initialize(account, topic, notification_id, event)
      @account, @topic, @notification_id, @event = account, topic, notification_id, event
    end

    def record
      Receipt.new(@account, @topic, @notification_id, @event).record
    end

    # The operator provisions the region's SNS signing chain outside the
    # request. No URL from the notification is ever fetched by the host.
    def self.signing_certificate(url, region, config)
      host = "sns.#{region}.amazonaws.com"
      return unless url.is_a?(String) && url.match?(%r{\Ahttps://#{Regexp.escape(host)}/SimpleNotificationService-[a-zA-Z0-9]+\.pem\z})

      pem = config.fetch(:signing_certificates, {}).stringify_keys[url]
      return unless pem.is_a?(String)
      leaf, *intermediates = OpenSSL::X509::Certificate.load(pem)
      return unless leaf && leaf.public_key.is_a?(OpenSSL::PKey::RSA)
      return unless OpenSSL::SSL.verify_certificate_identity(leaf, host) || OpenSSL::SSL.verify_certificate_identity(leaf, "sns.amazonaws.com")
      return unless trusted_store.verify(leaf, intermediates)

      leaf
    end

    def self.trusted_store
      OpenSSL::X509::Store.new.tap(&:set_default_paths)
    end
    private_class_method :signing_certificate, :trusted_store
  end
end
