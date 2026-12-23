class DraftProposal < ApplicationRecord
  class Unavailable < StandardError; end

  belongs_to :workspace
  belongs_to :user
  belongs_to :membership, optional: true
  belongs_to :mcp_token, optional: true
  belongs_to :broadcast, optional: true
  encrypts :subject, :body_markdown
  attr_readonly :user_id, :workspace_id, :membership_id, :source, :mcp_token_id, :request_id, :topic, :subject, :body_markdown
  validates :source, inclusion: { in: %w[mcp openai anthropic] }
  validates :request_id, format: { with: /\A[a-zA-Z0-9_-]{1,80}\z/ }, if: -> { source == "mcp" }
  validates :subject, presence: true, length: { maximum: 250 }, format: { without: /[[:cntrl:]]/ }
  validates :body_markdown, presence: true, length: { maximum: 20_000 }
  validates :topic, format: { with: MarketingPermission::TOPIC }

  def self.writable_tokens(member)
    McpToken.active.where(membership: member, writable: true)
  end

  def self.suggest!(member, source:, topic:, subject:, body_markdown:, token: nil, request_id: nil)
    member.with_lock do
      raise Unavailable unless %w[admin editor].include?(member.role)
      if source == "mcp"
        raise Unavailable unless writable_tokens(member).exists?(id: token&.id)
        prior = find_by(mcp_token: token, request_id: request_id)
        if prior
          raise Unavailable unless [ prior.subject, prior.topic, prior.body_markdown ] == [ subject, topic, body_markdown ]
          return prior
        end
      end
      suggestion = new(membership: member, user: member.user, workspace: member.workspace, source: source,
        topic: topic, subject: subject, body_markdown: body_markdown, mcp_token: token, request_id: request_id)
      suggestion.validate!
      suggestion.draft.validate!
      suggestion.save!
      suggestion
    end
  end

  def draft
    workspace.broadcasts.new(name: subject.first(160), topic: topic, subject: subject,
      body_markdown: body_markdown, channel_type: "email")
  end

  def resolve!(member, confirm:)
    with_lock do
      member.reload
      raise Unavailable unless member.id == membership_id && member.user_id == user_id &&
        member.workspace_id == workspace_id && %w[admin editor].include?(member.role)
      raise Unavailable if discarded_at || confirmed_at
      return update!(discarded_at: Time.current) unless confirm
      if source == "mcp"
        raise Unavailable unless self.class.writable_tokens(member).exists?(id: mcp_token_id)
      end
      message = draft
      message.save!
      update!(broadcast: message, confirmed_at: Time.current)
      message
    end
  end
end
