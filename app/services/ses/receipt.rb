module Ses
  class Receipt
    PRIORITY = %w[unknown provider_accepted delivered bounced complained].freeze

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

      attempt = lookup(mail)
      return false unless attempt && attempt.delivery.sender_snapshot&.fetch("from_address", nil) == mail["source"]
      digest = ChannelIdentity.digest_for(@account.workspace_id, "email", targets.first.strip.downcase)
      return false unless digest == attempt.address_digest

      delivery = attempt.delivery
      delivery.with_lock do
        attempt.reload
        return false if attempt.provider_message_id && attempt.provider_message_id != mail["messageId"]
        # A verified event can contradict a local rejection, even on an
        # earlier attempt. Keep the original response but close the retry path.
        return false unless delivery.status == "failed" || PRIORITY.include?(delivery.status)
        return true if attempt.delivery_receipts.exists?(notification_id: @notification_id)

        attempt.update!(provider_message_id: mail["messageId"]) unless attempt.provider_message_id
        receipt = attempt.delivery_receipts.create!(notification_id: @notification_id, event: status, received_at: Time.current)
        if %w[bounced complained].include?(status)
          AddressSuppression.insert_all([ { workspace_id: @account.workspace_id, channel_type: "email",
            address_digest: digest, reason: status == "bounced" ? "hard_bounce" : "complaint" } ],
            unique_by: :index_address_suppressions_on_target)
          SequenceEnrollment.suppress!(@account.workspace_id, digest)
        end
        delivery.update!(status: status) if delivery.status == "failed" || PRIORITY.index(status) > PRIORITY.index(delivery.status)
        if delivery.sequence_enrollment_id
          Sequences::Progress.reconcile!(delivery)
        elsif status == "delivered"
          Sequences::Enroll.from_receipt(receipt, @event.dig("delivery", "timestamp"))
        end
        true
      end
    rescue ActiveRecord::RecordNotUnique
      false
    end

    private

    def lookup(mail)
      scope = DeliveryAttempt.joins(:delivery).where(topic_arn: @topic,
        deliveries: { channel_account_id: @account.id, workspace_id: @account.workspace_id, marketing: true })
      tags = mail["tags"]
      return unless tags.nil? || tags.is_a?(Hash)
      if tags&.key?("relaymill_attempt")
        refs = tags["relaymill_attempt"]
        return unless refs.is_a?(Array) && refs.length == 1 && refs.first.is_a?(String)
        scope.find_by(reference: refs.first)
      else
        scope.find_by(provider_message_id: mail["messageId"])
      end
    end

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
