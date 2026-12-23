# frozen_string_literal: true

class WorkspaceInvitation < ApplicationRecord
  class Forbidden < StandardError; end
  class Unavailable < StandardError; end

  # Only the issuing response gets the code. Inspecting that result must
  # not disclose it, even before the controller separates it from the row.
  class Code < String
    def inspect = '"[FILTERED]"'
  end
  private_constant :Code

  ROLES = %w[viewer editor].freeze
  TOKEN_PATTERN = /\Armw_[0-9a-f]{64}\z/

  belongs_to :workspace
  belongs_to :issuer_membership, class_name: "Membership"
  encrypts :email_address
  self.filter_attributes += %i[email_address token_digest]
  attr_readonly :workspace_id, :issuer_membership_id, :email_address, :role, :token_digest, :expires_at

  validates :role, inclusion: { in: ROLES }
  validates :email_address, length: { maximum: 320 }, format: { with: URI::MailTo::EMAIL_REGEXP }

  scope :pending, -> { where(used_at: nil, revoked_at: nil).where("expires_at > ?", Time.current) }

  def pending?
    !used_at && !revoked_at && expires_at.future?
  end

  class << self
    def issue!(session_id:, workspace_id:, email_address:, role:)
      atomic do
        raise Forbidden if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

        issuer = admin!(session_id, workspace_id)
        token = Code.new("rmw_#{SecureRandom.hex(32)}")
        invitation = create!(workspace_id: issuer.workspace_id, issuer_membership: issuer, role: role,
          email_address: User.normalize_value_for(:email_address, email_address),
          token_digest: Digest::SHA256.hexdigest(token), expires_at: 24.hours.from_now)
        audit!(invitation, issuer.user_id, "INVITATION_ISSUED")
        [ invitation, token ]
      end
    end

    def revoke!(session_id:, workspace_id:, invitation_id:)
      atomic do
        actor = admin!(session_id, workspace_id)
        raise ActiveRecord::RecordNotFound unless valid_id?(invitation_id)

        invitation = where(workspace_id: actor.workspace_id).lock.find(invitation_id)
        raise Unavailable unless invitation.pending?

        invitation.update!(revoked_at: Time.current)
        audit!(invitation, actor.user_id, "INVITATION_REVOKED")
        invitation
      end
    end

    def redeem!(token:, session_id: nil, email_address: nil, &register)
      raise Unavailable unless token.is_a?(String) && token.valid_encoding? && TOKEN_PATTERN.match?(token)

      atomic do
        raise Forbidden if ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

        invitation = pending.lock.find_by(token_digest: Digest::SHA256.hexdigest(token))
        raise Unavailable unless invitation && issuing_admin?(invitation)

        user = recipient!(invitation.email_address, session_id, email_address, &register)
        raise Unavailable if Membership.exists?(workspace_id: invitation.workspace_id, user_id: user.id)
        # Creating a new account can cross the expiration boundary.
        raise Unavailable unless invitation.pending? && issuing_admin?(invitation)

        member = Membership.create!(workspace_id: invitation.workspace_id, user: user, role: invitation.role, approver: false)
        invitation.update!(used_at: Time.current)
        audit!(invitation, user.id, "INVITATION_REDEEMED")
        member
      end
    rescue ActiveRecord::RecordNotUnique
      raise Unavailable
    end

    private

    def atomic(&block)
      uncached { transaction(requires_new: true, &block) }
    end

    def valid_id?(value)
      return false unless value.is_a?(Integer) || value.is_a?(String)

      value.to_s.match?(/\A[1-9][0-9]{0,18}\z/) && value.to_i <= 2**63 - 1
    end

    def admin!(session_id, workspace_id)
      raise Forbidden unless valid_id?(session_id) && valid_id?(workspace_id)

      Membership.joins(user: :sessions).find_by(workspace_id: workspace_id, role: "admin",
        sessions: { id: session_id }) || raise(Forbidden)
    end

    def issuing_admin?(invitation)
      Membership.exists?(id: invitation.issuer_membership_id, workspace_id: invitation.workspace_id, role: "admin")
    end

    def recipient!(address, session_id, email_address)
      if block_given?
        raise Unavailable unless session_id.nil? && email_address.is_a?(String) &&
          User.normalize_value_for(:email_address, email_address) == address && !User.exists?(email_address: address)

        user = yield address.dup
        raise Unavailable unless user.is_a?(User) && user.persisted? && user.previously_new_record? &&
          User.exists?(id: user.id, email_address: address)
        user
      else
        raise Unavailable unless valid_id?(session_id) && email_address.nil?

        User.joins(:sessions).find_by(sessions: { id: session_id }, email_address: address) || raise(Unavailable)
      end
    end

    def audit!(invitation, actor_id, code)
      RailsAiAdmin::AuditEvent.create!(actor_ref: "raa:actor:User:#{actor_id}",
        tenant_ref: "raa:tenant:Workspace:#{invitation.workspace_id}", resource_key: "workspace_invitations",
        record_id: invitation.id.to_s, operation: code == "INVITATION_ISSUED" ? "create" : "update",
        status: "succeeded", origin: "ui", code: code, correlation_ref: SecureRandom.uuid, created_at: Time.current)
    end
  end
end
