class DispatchScheduledBroadcastsJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    now = Time.current.utc
    BroadcastApproval.due(now).find_each do |approval|
      return if Broadcasts.dispatch_paused?

      Broadcasts::Schedule.new(approval).start_if_due!(now)
      return if Broadcasts.dispatch_paused?
    end
    RelayMill::Channels::Campaigns.dispatch_due(now)
  end
end
