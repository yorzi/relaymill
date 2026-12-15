class DispatchScheduledBroadcastsJob < ApplicationJob
  def perform
    return if Broadcasts.dispatch_paused?

    now = Time.current.utc
    BroadcastApproval.due(now).find_each { |approval| Broadcasts::Schedule.new(approval).start_if_due!(now) }
    RelayMill::Channels::Campaigns.dispatch_due(now)
  end
end
