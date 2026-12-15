# frozen_string_literal: true

module RelayMill
  class ExtensionRegistry
    def initialize
      @entries = {}
      @lock = Mutex.new
    end

    def register(key, implementation)
      name = key.to_s
      raise ArgumentError, "An extension needs a name and implementation" if name.empty? || implementation.nil?

      @lock.synchronize do
        if @entries.key?(name) && !@entries.fetch(name).equal?(implementation)
          raise ArgumentError, "An extension is already registered as #{name}"
        end

        @entries[name] = implementation
      end
    end

    def fetch(key)
      @lock.synchronize { @entries.fetch(key.to_s) }
    end

    # Invoke extensions outside the registry lock, including during reloads.
    def implementations
      @lock.synchronize { @entries.values.freeze }
    end
  end
end
