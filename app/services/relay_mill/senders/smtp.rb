require "mail"
require "net/smtp"

module RelayMill
  module Senders
    class Smtp
      def self.setup_test(account:, user:)
        test_message(account: account, user: user, subject: "RelayMill channel test",
          text: "You requested a test of your workspace email channel.")
      end

      def self.test_message(account:, user:, subject:, text:, html: nil)
        return :paused if Broadcasts.dispatch_paused?

        body = { text: { data: text } }
        body[:html] = { data: html } if html
        submit(account, user.email_address, { subject: { data: subject }, body: body })
      end

      def self.submit_marketing(account:, payload:)
        addresses = payload.dig(:destination, :to_addresses)
        return [ "failed", nil ] unless addresses.is_a?(Array) && addresses.size == 1 && payload[:from_email_address] == account.from_address

        rejection = nil
        result = submit(account, addresses.first, payload.dig(:content, :simple)) { |code| rejection = code }
        # A successful DATA reply is acceptance. There is no event identifier.
        outcome = { smtp_accepted: "provider_accepted", unknown: "unknown" }.fetch(result, "failed")
        [ outcome, nil, rejection ]
      end

      def self.submit(account, recipient, message)
        settings = SmtpSettings.for_account(account)
        return :configuration unless settings && URI::MailTo::EMAIL_REGEXP.match?(recipient)
        return :configuration if message.dig(:subject, :data).match?(/[[:cntrl:]]/)

        encoded = encode(account, recipient, message)
        # Net::SMTP sends QUIT in ensure. A second error there must not
        # replace the reply to the message or supply evidence for a retry.
        result = nil
        settings.connect do |smtp|
          result = :unknown
          result = :smtp_accepted if smtp.send_message(encoded, account.from_address, recipient).status == "250"
        rescue Net::SMTPUnknownError
          result = :unknown
        rescue Net::SMTPError => error
          result = :smtp_rejected
          if error.is_a?(Net::SMTPServerBusy) && block_given?
            code = error.response&.status
            yield "SMTP-#{code}" if %w[450 451 452].include?(code)
          end
        end
        result || :unknown
      rescue ActiveRecord::Encryption::Errors::Base
        :configuration
      rescue Net::SMTPUnknownError, IOError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError
        result || :unknown
      rescue Net::SMTPError
        result || :smtp_rejected
      end
      private_class_method :submit

      def self.encode(account, recipient, message)
        mail = Mail.new
        mail.message_id = "<#{SecureRandom.uuid}@#{account.from_address.split("@").last}>"
        mail.from = account.from_address
        mail.reply_to = account.reply_to if account.reply_to
        mail.to = recipient
        mail.subject = message.dig(:subject, :data)
        message.fetch(:headers, []).each { |header| mail[header.fetch(:name)] = header.fetch(:value) }
        text = message.dig(:body, :text, :data)
        if (html = message.dig(:body, :html, :data))
          mail.text_part = Mail::Part.new(content_type: "text/plain; charset=UTF-8", body: text)
          mail.html_part = Mail::Part.new(content_type: "text/html; charset=UTF-8", body: html)
        else
          mail.content_type = "text/plain; charset=UTF-8"
          mail.body = text
        end
        mail.encoded
      end
      private_class_method :encode
    end
  end
end
