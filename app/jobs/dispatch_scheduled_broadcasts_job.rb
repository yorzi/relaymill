class DispatchScheduledBroadcastsJob < ApplicationJob
  def perform
    now = Time.current.utc
    BroadcastApproval.due(now).find_each { |approval| Broadcasts::Schedule.new(approval).start_if_due!(now) }
  end
end
