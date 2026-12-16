module Ses
  class Receipt
    # Retained Pro and Omni engines use this name when replaying a backup.
    PRIORITY = Broadcasts::ProviderReceipt::PRIORITY

    def self.valid_message_id?(value)
      value.is_a?(String) && value.bytesize.between?(1, 256) && value.match?(/\A[!-~]+\z/)
    end

    def initialize(account, topic, notification_id, event)
      @account, @topic, @notification_id, @event = account, topic, notification_id, event
    end

    def record
      mail = @event["mail"]
      return false unless mail.is_a?(Hash) && mail["sendingAccountId"].is_a?(String) &&
        mail["sendingAccountId"] == @topic.split(":")[4] && self.class.valid_message_id?(mail["messageId"])
      status, targets = event_data
      return false unless status && targets.is_a?(Array) && targets.one? && targets.first.is_a?(String)
      return false unless mail["destination"] == targets

      tags = mail["tags"]
      return false unless tags.nil? || tags.is_a?(Hash)
      if tags&.key?("relaymill_attempt")
        refs = tags["relaymill_attempt"]
        return false unless refs.is_a?(Array) && refs.length == 1 && refs.first.is_a?(String)
        reference = refs.first
      end
      Broadcasts::ProviderReceipt.record(account: @account, route: @topic, notification_id: @notification_id,
        message_id: mail["messageId"], reference: reference, from: mail["source"], to: targets.first,
        status: status, occurred_at: (@event.dig("delivery", "timestamp") if status == "delivered"))
    end

    private

    def event_data
      case @event["eventType"] || @event["notificationType"]
      when "Send"
        [ "provider_accepted", @event.fetch("mail")["destination"] ]
      when "Delivery"
        [ "delivered", @event["delivery"]["recipients"] ] if @event["delivery"].is_a?(Hash)
      when "Bounce"
        bounce = @event["bounce"]
        [ "bounced", emails(bounce["bouncedRecipients"]) ] if bounce.is_a?(Hash) && bounce["bounceType"] == "Permanent"
      when "Complaint"
        complaint = @event["complaint"]
        [ "complained", emails(complaint["complainedRecipients"]) ] if complaint.is_a?(Hash)
      end
    end

    def emails(recipients)
      recipients.map { |row| row["emailAddress"] if row.is_a?(Hash) } if recipients.is_a?(Array)
    end
  end
end
