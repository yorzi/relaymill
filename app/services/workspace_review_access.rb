# frozen_string_literal: true

class WorkspaceReviewAccess
  class Forbidden < StandardError; end
  class VerificationFailed < StandardError; end
  class Conflict < StandardError; end

  class << self
    def change!(session_id:, workspace_id:, membership_id:, password:, expected:, grant:)
      raise Forbidden unless valid_id?(session_id) && valid_id?(workspace_id)

      Membership.uncached do
        actor = operator!(session_id, workspace_id)
        raise Conflict unless [ [ false, true ], [ true, false ] ].include?([ expected, grant ])
        raise ActiveRecord::RecordNotFound unless valid_id?(membership_id)
        raise VerificationFailed unless password.is_a?(String) && password.valid_encoding? &&
          password.bytesize.between?(1, 72) && actor.authenticate(password)

        # Keep password verification outside SQLite's writer. A sign-out, reset
        # or membership change while it runs must still take effect.
        Membership.transaction(requires_new: true) do
          current = operator!(session_id, workspace_id)
          raise Forbidden unless current.id == actor.id
          raise VerificationFailed unless current.password_digest == actor.password_digest
          raise Forbidden if grant && ENV["RELAYMILL_RESTORE_REVIEW"] == "1"

          member = Membership.where(workspace_id: workspace_id).lock.find(membership_id)
          raise Conflict unless member.approver? == expected

          member.update!(approver: grant)
          audit!(current, member)
          member
        end
      end
    end

    private

    def valid_id?(value)
      return false unless value.is_a?(Integer) || value.is_a?(String)

      value.to_s.match?(/\A[1-9][0-9]{0,18}\z/) && value.to_i <= 2**63 - 1
    end

    def operator!(session_id, workspace_id)
      actor = User.joins(:sessions, :memberships).select(:id, :password_digest)
        .find_by(sessions: { id: session_id }, memberships: { workspace_id: workspace_id })
      raise Forbidden unless actor&.instance_operator?

      actor
    end

    def audit!(actor, member)
      RailsAiAdmin::AuditEvent.create!(actor_ref: "raa:actor:User:#{actor.id}",
        tenant_ref: "raa:tenant:Workspace:#{member.workspace_id}", resource_key: "memberships",
        record_id: member.id.to_s, operation: "update", status: "succeeded", origin: "ui",
        code: member.approver? ? "REVIEW_GRANTED" : "REVIEW_REVOKED", changed_fields: [ "approver" ],
        correlation_ref: SecureRandom.uuid, created_at: Time.current)
    end
  end
end
