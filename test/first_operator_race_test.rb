require_relative "../config/environment"
require "rails/test_help"

class FirstOperatorRaceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "concurrent first visits consume the credential once" do
    assert_empty InstanceBootstrap.all, "Run this check on an empty test instance"
    token = InstanceBootstrap.issue!
    names = 2.times.map { "synthetic-#{SecureRandom.hex(8)}" }
    ready = Concurrent::CountDownLatch.new(2)
    threads = names.map do |name|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          ready.count_down
          raise "Other claimant did not start" unless ready.wait(10)
          InstanceBootstrap.claim!(token: token, email_address: "#{name}@example.test",
            password: SecureRandom.hex(18), workspace_name: name)
          :claimed
        rescue InstanceBootstrap::Unavailable
          :closed
        end
      end
    end
    assert_equal %i[claimed closed], threads.map(&:value).sort
    assert_equal 1, Workspace.where(name: names).count
    assert InstanceBootstrap.sole.operator.instance_operator?
  ensure
    if names
      InstanceBootstrap.where(id: 1).delete_all
      Workspace.where(name: names).destroy_all
      User.where(email_address: names.map { |name| "#{name}@example.test" }).destroy_all
    end
  end
end
