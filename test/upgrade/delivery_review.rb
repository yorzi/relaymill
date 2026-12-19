# frozen_string_literal: true

require "digest"
require "open3"
require "sqlite3"

# Inside the disposable offline container, after the respective Rails process
# has exited. Use the tool bundled in the image, never one from the checkout.
phase = ARGV.fetch(0)
raise unless %w[insert review].include?(phase) && Dir.pwd == "/rails" && __dir__ == "/tmp/schedule-check"
raise unless ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && ENV["RELAYMILL_STORAGE_DIR"] == "#{__dir__}/stores"

waiting = "#{__dir__}/waiting.sqlite3"
held = "#{__dir__}/held.sqlite3"
target = phase == "insert" ? waiting : held
SQLite3::Database.open("#{__dir__}/stores/production_primary.sqlite3", readonly: true) do |db|
  db.execute("VACUUM INTO ?", [ target ])
end

if phase == "review"
  tool = "/rails/lib/relay_mill/compare-mcp-access"
  raise unless File.executable?(tool) && !File.symlink?(tool)
  fingerprints = -> { [ held, waiting ].map { |file| Digest::SHA256.file(file).hexdigest } }
  before = fingerprints.call
  out, err, status = Open3.capture3(RbConfig.ruby, tool, "--restore-review", held, waiting)
  raise unless status.success? && err.empty? && out.include?("review_sessions present=0")
  out, err, status = Open3.capture3(RbConfig.ruby, tool, "--delivery-review", held, waiting)
  expected = [
    "deliveries source_only=0 review_only=0 changed=1",
    "delivery_attempts source_only=1 review_only=0 changed=0",
    "delivery_receipts source_only=0 review_only=0 changed=0",
    "source_email awaiting_submission=0 unconfirmed=1",
    "review_email awaiting_submission=1 unconfirmed=0"
  ]
  raise unless status.exitstatus == 1 && err.empty? && (expected - out.lines(chomp: true)).empty?
  raise unless out.include?("Keep dispatch paused") && before == fingerprints.call
end
puts "PASS #{phase}"
