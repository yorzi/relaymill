class ManualEmailOptOut < ApplicationRecord
  SOURCES = %w[email phone in_person support].freeze

  belongs_to :contact_topic_opt_out
  belongs_to :recorded_by, class_name: "User"
  attr_readonly :contact_topic_opt_out_id, :recorded_by_id, :source
  validates :source, inclusion: { in: SOURCES }

  def self.recent_for(identity)
    where(contact_topic_opt_out_id: ContactTopicOptOut.for_identity(identity).select(:id))
      .preload(:contact_topic_opt_out).order(id: :desc).limit(10)
  end

  # Review and write use the same locked scope. Keep existing consent and
  # reader-initiated withdrawals intact, with no attribution to a delivery.
  def self.record!(contact:, identity:, member:, address_version:, scope:, topic:, source:)
    if scope == "all" && (topic.nil? || topic == "")
      topic = TopicUnsubscribe::ALL_TOPICS
    elsif scope != "topic" || !topic.is_a?(String) || !MarketingPermission::TOPIC.match?(topic)
      return :invalid
    end
    return :invalid unless SOURCES.include?(source)

    contact.with_lock do
      current = Membership.find_by(id: member.id, workspace_id: contact.workspace_id, user_id: member.user_id)
      next :forbidden unless current && %w[admin editor].include?(current.role)

      emails = contact.channel_identities.where(workspace_id: current.workspace_id, channel_type: "email").order(:id).to_a
      original = emails.find { |item| item.id == identity.id }
      next :changed unless original && original.address_version.to_s == address_version

      withdrawals = ContactTopicOptOut.for_identity(original)
      next :already if withdrawals.exists?(topic: [ topic, TopicUnsubscribe::ALL_TOPICS ])
      next :review unless yield(emails, topic) == true

      emails.each do |email|
        target = email.slice(:workspace_id, :contact_id, :channel_type, :address_digest).merge("topic" => topic)
        TopicUnsubscribe.record!(target)
      end
      create!(contact_topic_opt_out: withdrawals.find_by!(topic: topic), recorded_by_id: current.user_id, source: source)
      :saved
    end
  end
end
