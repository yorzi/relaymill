# frozen_string_literal: true

class WorkspaceReviewSummary
  attr_reader :broadcasts, :sequences, :pending, :channels

  def initialize(member, locale)
    workspace_id = member.workspace_id
    @broadcasts = BroadcastApproval.joins(:broadcast).where(broadcasts: { workspace_id: workspace_id })
    @sequences = SequenceVersion.joins(:sequence).where(workspace_id:, sequences: { workspace_id: })
    @pending = { broadcasts: @broadcasts.where(status: "pending").count,
      sequences: @sequences.where(status: "pending").count }
    @channels = RelayMill::Channels::Campaigns.pending_reviews(member, locale)
  end

  def total
    return if channels.incomplete

    pending.values.sum + channels.items.sum(&:count)
  end
end
