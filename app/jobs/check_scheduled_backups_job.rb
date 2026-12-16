class CheckScheduledBackupsJob < ApplicationJob
  queue_as :backups

  def perform
    return if Broadcasts.dispatch_paused?

    adapters = RelayMill::Backups::Registry.implementations
    return if adapters.empty?

    operator = InstanceBootstrap.find_by(id: 1)&.operator
    return unless operator&.instance_operator?

    adapters.each { |adapter| adapter.enqueue_due(operator) }
  end
end
