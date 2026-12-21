# frozen_string_literal: true

phase = ARGV.fetch(0)
raise unless %w[pages verify].include?(phase) && ENV["RAILS_ENV"] == "production" && Dir.pwd == "/rails" &&
  __dir__ == "/tmp/consent" && File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR")) == "#{__dir__}/stores" &&
  ENV["RELAYMILL_KEY_FILE"] == "#{__dir__}/instance.keys" && ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" &&
  ENV["RELAYMILL_MCP_ORIGIN"] == "https://localhost"

require File.expand_path("config/environment")
require_relative "consent_check"

pages = ConsentCheck.run(phase)
File.write(File.join(__dir__, "pages.json"), pages) if phase == "pages"
puts "PASS #{phase}"
