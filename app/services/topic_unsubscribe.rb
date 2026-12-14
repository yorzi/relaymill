class TopicUnsubscribe
  ALL_TOPICS = "*"
  PURPOSE = "relaymill/topic-unsubscribe/v1"

  def self.issue(identity, topic:)
    raise ArgumentError unless identity.persisted? && !identity.changed? && topic.is_a?(String) && MarketingPermission::TOPIC.match?(topic)

    target = identity.slice(:workspace_id, :contact_id, :channel_type, :address_digest).merge(topic: topic)
    encryptor.encrypt_and_sign(target, purpose: PURPOSE)
  end

  def self.resolve(token)
    return unless token.is_a?(String) && token.bytesize.between?(1, 2048)

    encryptor.decrypt_and_verify(token, purpose: PURPOSE)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  # The encrypted link is randomized on each submission. Its digest can
  # identify the originating attempt without storing a working link.
  def self.digest(token)
    Digest::SHA256.hexdigest(token)
  end

  def self.record!(target, token: nil)
    Suppression.transaction do
      attribute = token && !recorded?(target)
      address_scope = target.except("contact_id")
      Suppression.insert_all([ address_scope ], unique_by: :index_suppressions_on_target)
      contact_id = target["contact_id"]
      # Legacy links identify an address only. Never infer their original contact from a later assignment.
      if contact_id && Contact.exists?(workspace_id: target["workspace_id"], id: contact_id)
        scope = target.except("address_digest").merge("contact_id" => contact_id)
        ContactTopicOptOut.insert_all([ scope ], unique_by: :index_contact_opt_outs_on_scope)
      end
      if target["channel_type"] == "email"
        SequenceEnrollment.suppress!(target["workspace_id"], target["address_digest"], contact_id: contact_id, topic: target["topic"])
      end
      attribute_to_attempt(target, token) if attribute
    end
  end

  def self.attribute_to_attempt(target, token)
    deliveries = Delivery.where(target.slice("workspace_id", "contact_id", "channel_type")).where(marketing: true)
    attempt = DeliveryAttempt.find_by(unsubscribe_digest: digest(token), address_digest: target["address_digest"],
      delivery_id: deliveries.select(:id))
    return unless attempt
    return if DeliveryAttempt.where(delivery_id: attempt.delivery_id).where.not(unsubscribed_at: nil).exists?

    attempt.update!(unsubscribed_at: Time.current)
  end
  private_class_method :attribute_to_attempt

  def self.recorded?(target)
    target = target.merge("topic" => [ target.fetch("topic"), ALL_TOPICS ])
    Suppression.exists?(target.except("contact_id")) ||
      (target["contact_id"] && ContactTopicOptOut.exists?(target.except("address_digest")))
  end

  def self.encryptor
    key = Rails.application.key_generator.generate_key(PURPOSE, 32)
    ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON, url_safe: true)
  end
  private_class_method :encryptor
end
