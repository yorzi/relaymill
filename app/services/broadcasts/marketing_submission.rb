module Broadcasts
  class MarketingSubmission
    def self.submit(audience_cache: nil)
      OutboundCalls.check_transactions!
      submission = yield
      return unless submission

      attempt, account, payload, consent = submission
      sender = RelayMill::Senders::Registry.fetch(account.provider)
      # The operator's retry was recorded even if a hold now prevents
      # dispatch. Keep the unknown outcome and never reopen the claim.
      return attempt if Broadcasts.dispatch_paused?

      return attempt unless MarketingHandoff.allowed?(attempt, account, consent, audience_cache: audience_cache)
      return attempt if Broadcasts.dispatch_paused?

      OutboundCalls.check_transactions!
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
      if account.ses?
        payload[:configuration_set_name] = profile.fetch("configuration_set")
        payload[:email_tags] = [ { name: "relaymill_attempt", value: reference } ]
      elsif account.extension_sender?
        payload[:reference] = reference
        payload[:receipt_route] = profile.fetch("receipt_route")
      end
      # topic_arn is the persisted receipt namespace. SMTP has none.
      route = account.ses? ? profile.fetch("topic_arn") : payload.fetch(:receipt_route, "")
      delivery.update!(status: "unknown")
      attempt = delivery.delivery_attempts.create!(reference: reference, outcome: "unknown", started_at: Time.current,
        unsubscribe_digest: TopicUnsubscribe.digest(token), retry_of_id: previous&.id, authorized_by_id: operator&.id,
        address_digest: identity.address_digest, topic_arn: route)
      # A hold during rendering or persistence can still roll back the entire
      # claim, including a new sequence delivery or a manual retry.
      raise ActiveRecord::Rollback if Broadcasts.dispatch_paused?

      [ attempt, account, payload, consent ]
    end
  end
end
