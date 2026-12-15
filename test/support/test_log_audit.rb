# frozen_string_literal: true

# Test process only. Compare the real log against the exact generated
# fixture values. Never print matching lines or persist a secret dictionary.
class TestLogAudit
  def self.watch(category, *values)
    @instance ||= new
    @instance.watch(category, *values)
  end

  def self.verify!
    @instance&.verify!
  end

  def self.expect(*messages)
    @instance ||= new
    @instance.expect(*messages)
  end

  def initialize
    raise "Test only" unless Rails.env.test?
    @path = Rails.application.config.paths["log"].first
    @values = {}
    @messages = []
    @offset = File.size(@path)
    @marker = SecureRandom.hex(12)
    Rails.logger.info("Start synthetic log verification #{@marker}")
  end

  def expect(*messages)
    @messages.concat(messages)
  end

  def watch(category, *values)
    values.each do |value|
      raise "Missing synthetic #{category} value" unless value.is_a?(String) && value.bytesize >= 8
      @values[value.b] = category
    end
  end

  def verify!
    seen = false
    missing = @messages.uniq
    matches = {}
    File.open(@path, "rb") do |log|
      log.seek(@offset)
      log.each_line do |line|
        seen = true if line.include?(@marker)
        missing.delete_if { |message| line.include?(message) }
        @values.each { |value, category| matches[category] = true if line.include?(value) }
      end
    end
    raise "Test log missing or truncated" unless seen
    raise "Test log contained synthetic values for #{matches.keys.sort.join(', ')}" if matches.any?
    raise "Expected lifecycle diagnostics missing" if missing.any?
    puts "PASS log check for #{@values.size} synthetic values across #{@values.values.uniq.size} categories"
  end
end

Minitest.after_run { TestLogAudit.verify! } if defined?(Minitest) && Minitest.respond_to?(:after_run)
