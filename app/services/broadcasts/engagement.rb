module Broadcasts
  # The destination is registered from the rendered author content. Never
  # accept a URL from a reader, a preview or a personalization value.
  class Engagement
    PURPOSE = "relaymill/message-engagement/v1"
    VISIT = Data.define(:attempt, :consent_reference, :link)

    def self.instrument(html, broadcast:, reference:, consent:, origin:)
      return html unless consent

      document = Nokogiri::HTML5.parse(html)
      issue = lambda do |action, link = nil|
        target = [ reference, consent.reference, link&.id, link&.fingerprint ]
        token = encryptor.encrypt_and_sign(target, purpose: "#{PURPOSE}/#{action}")
        path = "#{origin}/mail/#{action}?token=#{token}"
        link ? "#{path}&url_id=#{link.id}" : path
      end
      document.css("a[href]").each do |node|
        link = BroadcastLink.register(broadcast, node["href"])
        node["href"] = issue.call("click", link) if link
      end
      # Insert before the separately generated postal and unsubscribe footer.
      document.at_css("body").add_child(
        %(<a href="#{issue.call("probe")}" aria-hidden="true" tabindex="-1" hidden style="display:none!important"></a>) +
        %(<img src="#{issue.call("open")}" width="1" height="1" alt="" aria-hidden="true">)
      )
      document.to_html
    end

    def self.resolve(action, token, url_id)
      return unless token.is_a?(String) && token.bytesize.between?(1, 2048)

      data = encryptor.decrypt_and_verify(token, purpose: "#{PURPOSE}/#{action}")
      return unless data.is_a?(Array) && data.size == 4
      reference, consent_reference, id, fingerprint = data
      attempt = DeliveryAttempt.find_by(reference: reference)
      return unless attempt&.delivery&.marketing?
      if action == "click"
        return unless id && url_id == id.to_s
        link = BroadcastLink.find_by(id: id, broadcast_id: attempt.delivery.broadcast_id, fingerprint: fingerprint)
        return unless link
      elsif id || url_id
        return
      end
      VISIT.new(attempt, consent_reference, link)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      nil
    end

    def self.record(visit, action, request, time)
      return if request.head? || Broadcasts.dispatch_paused?

      delivery = visit.attempt.delivery
      delivery.with_lock do
        consent = current_consent(delivery, visit)
        return unless consent

        window = ClickEvent.where(delivery_attempt_id: delivery.delivery_attempts.select(:id),
          occurred_at: (time - 5.seconds)..(time + 5.seconds))
        attributes = { tracking_consent: consent, delivery_attempt: visit.attempt, occurred_at: time }
        if action == "probe"
          ClickEvent.create!(**attributes, automated: true)
          window.links.where(automated: false).update_all(automated: true)
        else
          automated = automated_request?(request, time - visit.attempt.started_at) ||
            (action == "click" && window.probes.exists?)
          model = action == "click" ? ClickEvent : OpenEvent
          model.create!(**attributes, broadcast_link: visit.link, automated: automated)
        end
      end
    end

    def self.current_consent(delivery, visit)
      approval = delivery.broadcast_approval
      broadcast = approval.broadcast
      account = broadcast.channel_account
      return unless account && account.id == delivery.channel_account_id
      return unless approval.intent["marketing"] == MarketingProfile.for(account)

      identity = BroadcastRecipient.frozen_identity(broadcast, delivery.contact_id, delivery.channel_identity_id)
      return unless identity && identity.address_digest == visit.attempt.address_digest
      return unless identity.recipient_status(topic: broadcast.topic, version: delivery.address_version) == :permission_recorded

      consent = TrackingConsent.for_approval(approval, identity)
      consent if consent && consent.reference == visit.consent_reference
    rescue BroadcastApproval::InvalidSubmission
      nil
    end

    def self.automated_request?(request, elapsed)
      return true if request.user_agent.to_s.match?(/AppleMailPrivacyProtection|Apple Mail Privacy Protection|GoogleImageProxy|Proofpoint|Mimecast|Barracuda/i)
      # Speculative loads can arrive well after the initial delivery window.
      return true if %w[HTTP_SEC_PURPOSE HTTP_PURPOSE HTTP_X_SEC_PURPOSE].any? { |key|
        request.get_header(key).to_s.match?(/(?:\A|,)\s*prefetch\s*(?:[;,]|\z)/i)
      }

      interaction = request.get_header("HTTP_SEC_FETCH_USER") == "?1" &&
        request.get_header("HTTP_SEC_FETCH_MODE") == "navigate"
      elapsed < 2 && !interaction
    end

    def self.encryptor
      key = Rails.application.key_generator.generate_key(PURPOSE, 32)
      ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON, url_safe: true)
    end
    private_class_method :current_consent, :automated_request?, :encryptor
  end
end
