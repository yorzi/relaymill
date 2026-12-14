module Broadcasts
  # A restored primary database can contain actionable work even with a fresh queue.
  def self.dispatch_paused?
    ENV.fetch("RELAYMILL_PAUSE_DISPATCH", "0") != "0"
  end
end
