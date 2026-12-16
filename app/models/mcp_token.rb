class McpToken < ApplicationRecord
  belongs_to :oauth_access_token, class_name: "Doorkeeper::AccessToken", optional: true
  belongs_to :membership
  belongs_to :workspace
  belongs_to :user
  attr_readonly :oauth_access_token_id, :membership_id, :workspace_id, :user_id, :token_digest, :writable, :expires_at

  attr_readonly :broadcast_submission, :broadcast_scheduling

  scope :active, -> {
    live = where(revoked_at: nil).where("expires_at > ?", Time.current)
    personal = live.where(oauth_access_token_id: nil)
    origin = ENV["RELAYMILL_MCP_ORIGIN"]
    if origin.present? && ENV["RELAYMILL_RESTORE_REVIEW"] != "1"
      linked = Doorkeeper::AccessToken.where(revoked_at: nil, resource: "#{origin}/mcp")
      personal.or(live.where(oauth_access_token_id: linked.select(:id)))
    else
      personal
    end
  }

  # Only explicit choices on a fresh consent form extend the base access.
  # Neither client metadata nor a tool argument is a source of these values.
  def self.broadcast_choices(form, read:, write:)
    submit, schedule = form.values_at("broadcast_submission", "broadcast_scheduling")
    return unless [ submit, schedule ].compact.all? { |value| value == "1" }
    return if (submit || schedule) && (!write || ENV["RELAYMILL_RESTORE_REVIEW"] == "1")
    return if submit && !read

    { broadcast_submission: submit == "1", broadcast_scheduling: schedule == "1" }
  end

  def broadcast_allowed?(action)
    return false if ENV["RELAYMILL_RESTORE_REVIEW"] == "1" || !write_allowed?

    case action
    when :submit
      read_allowed? && broadcast_submission? && (!oauth_access_token_id || oauth_access_token.broadcast_submission?)
    when :schedule
      broadcast_scheduling? && (!oauth_access_token_id || oauth_access_token.broadcast_scheduling?)
    else
      false
    end
  end

  # The same membership and lifetime must govern tool access and later
  # personal confirmation of a proposal. Persist only the hashed token.
  def self.attach!(member, access)
    raise ActiveRecord::RecordNotFound unless access.membership_id == member.id &&
      access.resource_owner_id == member.user_id && access.workspace_id == member.workspace_id

    create!(membership: member, user: member.user, workspace: member.workspace,
      token_digest: access.token, writable: access.scopes.include?("mcp:write"),
      broadcast_submission: access.broadcast_submission?, broadcast_scheduling: access.broadcast_scheduling?,
      expires_at: access.created_at + access.expires_in.seconds, oauth_access_token: access)
  end

  def self.authenticate_oauth(raw)
    return unless raw.is_a?(String) && raw.bytesize.between?(32, 256)

    access = Doorkeeper::AccessToken.by_token(raw)
    return unless access&.accessible? && access.application.issuer == ENV["RELAYMILL_MCP_ORIGIN"]

    active.joins(:membership).find_by(oauth_access_token_id: access.id, token_digest: access.token)
  end

  def revoke!
    with_lock do
      oauth_access_token&.revoke
      update!(revoked_at: Time.current)
    end
  end

  def read_allowed?
    !oauth_access_token_id || oauth_access_token.scopes.include?("mcp:read")
  end

  def self.issue!(membership, writable:, broadcast_submission: false, broadcast_scheduling: false)
    membership.with_lock do
      raise ActiveRecord::RecordNotFound if writable && membership.role == "viewer"
      if broadcast_submission || broadcast_scheduling
        raise ActiveRecord::RecordNotFound unless writable && ENV["RELAYMILL_RESTORE_REVIEW"] != "1"
      end
      raw = "rm_" + SecureRandom.urlsafe_base64(32)
      issued = create!(membership: membership, workspace: membership.workspace, user: membership.user, token_digest: Digest::SHA256.hexdigest(raw),
        writable: writable, broadcast_submission: broadcast_submission.equal?(true),
        broadcast_scheduling: broadcast_scheduling.equal?(true), expires_at: 30.days.from_now)
      yield issued if block_given?
      raw
    end
  end

  def self.authenticate(raw)
    return unless raw.is_a?(String) && raw.match?(/\Arm_[A-Za-z0-9_-]{43}\z/)

    active.joins(:membership).find_by(oauth_access_token_id: nil, token_digest: Digest::SHA256.hexdigest(raw))
  end

  def write_allowed?
    writable? && %w[admin editor].include?(membership.role)
  end
end
