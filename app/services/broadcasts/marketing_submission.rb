module Broadcasts
  class MarketingSubmission
    def self.submit
      OutboundCalls.check_transactions!
      submission = yield
      return unless submission

      attempt, account, payload = submission
      sender = RelayMill::Senders::Registry.fetch(account.provider)
      result, message_id, rejection = sender.submit_marketing(account: account, payload: payload)
      attempt.record_response!(result, message_id, rejection_code: rejection)
      attempt
    end

    # Both schedulers have already bound an approved sender, message and
    # identity. Keep the claim, reference and attempt in the caller's lock.
    def self.prepare(delivery, content, identity, profile, consent: nil, previous: nil, operator: nil)
      account = content.channel_account
      token = TopicUnsubscribe.issue(identity, topic: content.topic)
      reference = SecureRandom.uuid
      message = MarketingMessage.render(content, identity, profile, unsubscribe_token: token, reference: reference, consent: consent)
      # Persist the uncertain outcome before leaving the transaction. A crash
      # after this point must never turn the same attempt back into a claim.
      payload = { from_email_address: account.from_address, destination: { to_addresses: [ identity.address ] },
        content: { simple: message } }
      unless account.smtp?
        payload[:configuration_set_name] = profile.fetch("configuration_set")
        payload[:email_tags] = [ { name: "relaymill_attempt", value: reference } ]
      end
      delivery.update!(status: "unknown")
      attempt = delivery.delivery_attempts.create!(reference: reference, outcome: "unknown", started_at: Time.current,
        unsubscribe_digest: TopicUnsubscribe.digest(token), retry_of_id: previous&.id, authorized_by_id: operator&.id,
        address_digest: identity.address_digest, topic_arn: account.smtp? ? "" : profile.fetch("topic_arn"))
      [ attempt, account, payload ]
    end
  end
end
