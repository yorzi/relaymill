class TopicUnsubscribe
  PURPOSE = "relaymill/topic-unsubscribe/v1"

  def self.issue(identity, topic:)
    raise ArgumentError unless identity.persisted? && !identity.changed? && topic.is_a?(String) && topic.match?(/\A[a-z0-9][a-z0-9_-]{0,79}\z/)

    target = identity.slice(:workspace_id, :channel_type, :address_digest).merge(topic: topic)
    encryptor.encrypt_and_sign(target, purpose: PURPOSE)
  end

  def self.resolve(token)
    return unless token.is_a?(String) && token.bytesize.between?(1, 2048)

    encryptor.decrypt_and_verify(token, purpose: PURPOSE)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  def self.encryptor
    key = Rails.application.key_generator.generate_key(PURPOSE, 32)
    ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON, url_safe: true)
  end
  private_class_method :encryptor
end
