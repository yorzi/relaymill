# frozen_string_literal: true

module Broadcasts
  # A channel extension owns the frozen request and matches_draft? check.
  # Core checks the current reviewer under the broadcast lock in either case.
  module ApprovalDecision
    def decide!(user, decision)
      raise ArgumentError unless %w[approved rejected].include?(decision)
      broadcast.with_lock do
        raise BroadcastApproval::Forbidden unless broadcast.workspace.memberships.exists?(user: user, approver: true)
        reload
        if submitted_by_id == user.id && RelayMill::Reviews.separate_reviewer?(broadcast.workspace_id)
          raise BroadcastApproval::Forbidden
        end
        return :conflict unless %w[pending approved].include?(status)
        unless matches_draft?
          update!(status: "superseded")
          return :conflict
        end
        return :ok if status == decision
        return :conflict unless status == "pending"

        update!(status: decision, decided_by: user, decided_at: Time.current)
        :ok
      end
    end

    def revoke!(user)
      broadcast.with_lock do
        raise BroadcastApproval::Forbidden unless broadcast.workspace.memberships.exists?(user: user, approver: true)
        reload
        return :ok if status == "revoked"
        return :conflict unless status == "approved"

        update!(status: "revoked", revoked_by: user, revoked_at: Time.current)
        :ok
      end
    end
  end
end
