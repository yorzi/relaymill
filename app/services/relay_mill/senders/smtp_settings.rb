require "ipaddr"
require "net/smtp"

module RelayMill
  module Senders
    # Operators pin one destination per workspace. No DNS lookup or request
    # parameter can select a transport, credential or envelope sender.
    class SmtpSettings
      RESERVED = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16
        172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16
        198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/3].map { |range| IPAddr.new(range) }.freeze
      HOST = /\A(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}\z/
      attr_reader :from_address, :reply_to, :workspace_id, :port
      private_class_method :new

      # Instance mail must never fall back to a workspace's channel.
      def self.for_password_recovery
        return if Broadcasts.dispatch_paused?

        config = Rails.application.config.x.password_recovery
        return unless config.is_a?(Hash) && config[:enabled] == true

        settings = new(nil, config)
        settings if settings.valid?
      end

      def self.for_workspace(id)
        channels = Rails.application.config.x.smtp_channels
        config = channels[:"workspace_#{id}"] if channels.is_a?(Hash)
        return unless config.is_a?(Hash) && config[:enabled] == true

        settings = new(id, config)
        settings if settings.valid?
      end

      def self.for_account(account)
        return unless account&.smtp?

        settings = for_workspace(account.workspace_id)
        settings if settings&.matches?(account)
      end

      def initialize(id, config)
        @workspace_id, @config = id, config
        @from_address, @reply_to, @port = config.values_at(:from_address, :reply_to, :port)
      end

      def inspect
        "#<#{self.class.name} workspace_id=#{workspace_id}>"
      end

      def valid?
        host, ip, username, password = @config.values_at(:host, :ipv4, :username, :password)
        return false unless [ 465, 587 ].include?(port) && port.is_a?(Integer)
        return false unless host.is_a?(String) && host.length <= 253 && HOST.match?(host)
        return false unless ip.is_a?(String) && ip.match?(/\A\d{1,3}(?:\.\d{1,3}){3}\z/)

        address = IPAddr.new(ip)
        return false if address.to_s != ip || RESERVED.any? { |range| range.include?(address) }
        return false unless [ username, password ].all? { |s| s.is_a?(String) && s.bytesize.between?(1, 512) && s.present? && !s.match?(/[[:cntrl:]]/) }

        mailbox?(from_address) && (reply_to.nil? || mailbox?(reply_to))
      rescue IPAddr::InvalidAddressError
        false
      end

      def matches?(account)
        account.smtp? && account.workspace_id == workspace_id && account.from_address == from_address &&
          account.reply_to == reply_to && account.credentials == { "binding" => fingerprint }
      end

      def activate!(workspace)
        raise ArgumentError unless workspace.id == workspace_id

        workspace.with_lock do
          account = workspace.channel_accounts.find_or_initialize_by(provider: "smtp")
          return account if matches?(account)

          account.update!(from_address: from_address, reply_to: reply_to, region: "", credentials: { "binding" => fingerprint })
          account
        end
      end

      def marketing
        @config[:marketing] if @config[:marketing].is_a?(Hash)
      end

      def connect(&block)
        OutboundCalls.check_transactions!
        smtp = Net::SMTP.new(@config.fetch(:ipv4), port, tls: port == 465, starttls: port == 587 ? :always : false,
          tls_hostname: @config.fetch(:host), tls_verify: true, ssl_context_params: { verify_hostname: true })
        smtp.open_timeout = 10
        smtp.read_timeout = 20
        smtp.start(helo: from_address.split("@").last, user: @config.fetch(:username), secret: @config.fetch(:password),
          authtype: :plain, &block)
      end

      private

      def mailbox?(address)
        address.is_a?(String) && address.bytesize <= 254 && URI::MailTo::EMAIL_REGEXP.match?(address)
      end

      def fingerprint
        key = Rails.application.key_generator.generate_key("relaymill/smtp-binding/v1", 32)
        fields = [ workspace_id, from_address, reply_to, port, *@config.values_at(:host, :ipv4, :username, :password) ]
        OpenSSL::HMAC.hexdigest("SHA256", key, fields.to_json)
      end
    end
  end
end
