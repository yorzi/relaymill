# frozen_string_literal: true

# Commit the change after the durable claim releases its lock, while
# the worker still holds the payload it prepared before committing.
module AfterMarketingAttempt
  def after_marketing_attempt(change)
    count = 0
    hook = lambda do |attempt|
      OutboundCalls.check_transactions!
      assert_equal "unknown", attempt.outcome
      count += 1
      change.call
    end
    listener = lambda do |record|
      hook.call(record)
    end
    DeliveryAttempt.after_create_commit(listener)
    yield
    assert_equal 1, count
  ensure
    DeliveryAttempt.skip_callback(:commit, :after, listener)
  end
end
