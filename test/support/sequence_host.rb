require_relative "sequence_fixture"

module SequenceHost
  extend ActiveSupport::Concern
  include SequenceFixture

  included do
    self.use_transactional_tests = false

    setup do
      @prefix = Rack::Attack.cache.prefix
      Rack::Attack.cache.prefix = "sequence-#{SecureRandom.hex(6)}"
      @password = SecureRandom.hex(16)
      @user = User.create!(email_address: "#{SecureRandom.hex(8)}@example.test", password: @password)
      @workspace = Workspace.create!(name: "Studio")
      @membership = @workspace.memberships.create!(user: @user, role: "admin", approver: true)
      setup_audience(@workspace, @user)
      @sequence = @workspace.sequences.create!(name: "Welcome")
      travel_to 1.minute.from_now
    end

    teardown do
      Rack::Attack.cache.prefix = @prefix
      Rails.application.config.x.ses_marketing = {}
      Rails.application.config.x.smtp_channels = {}
      steps = Delivery.where(workspace_id: @workspace.id).where.not(sequence_step_id: nil)
      history = DeliveryAttempt.where(delivery_id: steps.select(:id))
      DeliveryReceipt.where(delivery_attempt_id: history.select(:id)).delete_all
      history.delete_all
      steps.delete_all
      @workspace.sequences.destroy_all
      attempts = DeliveryAttempt.where(delivery_id: Delivery.where(workspace_id: @workspace.id).select(:id))
      DeliveryReceipt.where(delivery_attempt_id: attempts.select(:id)).delete_all
      attempts.delete_all
      [ Delivery, BroadcastRecipient, Suppression, AddressSuppression, ContactTopicOptOut, ContactDeletion ].each do |model|
        model.where(workspace_id: @workspace.id).delete_all
      end
      BroadcastApproval.where(broadcast_id: @workspace.broadcasts.select(:id)).delete_all
      MarketingPermission.where(channel_identity_id: ChannelIdentity.where(workspace_id: @workspace.id).select(:id)).delete_all
      @workspace.destroy!
      ContactDeletion.where(workspace_id: @workspace.id).delete_all
      @other&.destroy!
      @user.destroy!
    end
  end

  private

  def submit(**overrides)
    SequenceVersion.submit!(@sequence, @user, attributes: @fields.merge(overrides), steps: @steps,
      replaces: @sequence.versions.maximum(:id))
  end

  def approve(**overrides)
    version = submit(**overrides)
    assert_equal :ok, version.decide!(@user, "approved")
    version
  end

  def entries
    @sequence.enrollments.order(:id)
  end

  def race(count, &block)
    ready = Queue.new
    release = Queue.new
    threads = count.times.map do |i|
      Thread.new do
        ApplicationRecord.connection_pool.with_connection do
          ready << i
          release.pop
          block.call(i)
        end
      end
    end
    count.times { ready.pop }
    count.times { release << true }
    threads.map(&:value)
  end
end
