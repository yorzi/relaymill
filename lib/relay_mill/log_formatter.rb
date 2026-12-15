# frozen_string_literal: true

module RelayMill
  # Parameter filters cannot see route segments, router errors or credentials
  # embedded in a transport exception. Sanitize the formatted copy only.
  class LogFormatter < ActiveSupport::Logger::SimpleFormatter
    def call(...)
      line = super
      return "[FILTERED invalid log entry]\n" unless line.valid_encoding? && line.encoding.ascii_compatible?

      line.gsub!(%r{(/hooks/[^/\s?"']+/)[^\s?"'/]+}, '\1[FILTERED]')
      line.gsub!(/(\bBearer[ \t]+)[^\s"',]+/i, '\1[FILTERED]')
      line
    end
  end
end
