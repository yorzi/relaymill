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

  def self.record!(target)
    Suppression.transaction do
      address_scope = target.except("contact_id")
      Suppression.insert_all([ address_scope ], unique_by: :index_suppressions_on_target)
      contact_id = target["contact_id"]
      # Legacy links identify an address only. Never infer their original contact from a later assignment.
      if contact_id && Contact.exists?(workspace_id: target["workspace_id"], id: contact_id)
        scope = target.except("address_digest").merge("contact_id" => contact_id)
        ContactTopicOptOut.insert_all([ scope ], unique_by: :index_contact_opt_outs_on_scope)
      end
    end
  end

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
