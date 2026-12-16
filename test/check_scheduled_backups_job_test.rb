require_relative "../config/environment"
require "rails/test_help"

class CheckScheduledBackupsJobTest < ActiveSupport::TestCase
  test "the host only offers the current operator to an installed backup adapter outside recovery" do
    previous = ENV["RELAYMILL_PAUSE_DISPATCH"]
    ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
    calls = []
    adapter = Object.new
    adapter.define_singleton_method(:enqueue_due) { |operator| calls << operator.id }
    assert_empty RelayMill::Backups::Registry.implementations
    assert_no_queries_match(/instance_bootstraps|users/i) { CheckScheduledBackupsJob.perform_now }
    registry = RelayMill::ExtensionRegistry.new
    registry.register(:sample, adapter)
    stub_const(RelayMill::Backups, :Registry, registry) do
      token = InstanceBootstrap.issue!
      CheckScheduledBackupsJob.perform_now
      assert_empty calls
      operator = InstanceBootstrap.claim!(token:, email_address: "operator@example.test",
        password: SecureRandom.hex(24), workspace_name: "Archive")
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "1"
      CheckScheduledBackupsJob.perform_now
      assert_empty calls
      ENV["RELAYMILL_PAUSE_DISPATCH"] = "0"
      CheckScheduledBackupsJob.perform_now
      assert_equal [ operator.id ], calls
    end
  ensure
    ENV["RELAYMILL_PAUSE_DISPATCH"] = previous
  end

  test "the recurring task has a fixed interval and accepts no operator input" do
    task = Rails.application.config_for(:recurring, env: "production").fetch(:check_scheduled_backups)
    assert_equal({ class: "CheckScheduledBackupsJob", schedule: "every 15 minutes" }, task)
    assert_equal "backups", CheckScheduledBackupsJob.queue_name
  end
end
