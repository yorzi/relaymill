module Broadcasts
  # A restored primary database can contain actionable work even with a fresh queue.
  def self.dispatch_paused?
    # Review and the operator's dispatch hold are independent. Clearing
    # either one must leave the other in effect.
    ENV["RELAYMILL_RESTORE_REVIEW"] == "1" || ENV.fetch("RELAYMILL_PAUSE_DISPATCH", "0") != "0"
  end
end
