# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

abort "Usage: ruby test/upgrade/packaged_guide.rb IMAGE_ID" unless ARGV.one?
image = ARGV.first
platform = PackagedUpgrade.platform(image)
payload = PackagedUpgrade.pack_files(
  "probe.rb" => File.binread(File.join(__dir__, "guide_language.rb")),
  "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n",
  "password" => SecureRandom.hex(24)
)
script = <<~'SH'
  umask 077
  root=/tmp/guide-check
  mkdir -p "$root/stores"
  tar -xf - -C "$root"
  export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
  for phase in prepare reopen; do
    if [ "$phase" = reopen ]; then
      export RELAYMILL_RESTORE_REVIEW=1
      unset RELAYMILL_PAUSE_DISPATCH
    fi
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$phase" > "$root/check.log" 2>&1 || { echo "$phase"; exit 12; }
    grep -qx "PASS $phase" "$root/check.log" || exit 13
  done
SH
output, _, status = PackagedUpgrade.isolated(image, platform, script, payload, "guide-check")
phase = %w[prepare reopen].include?(output.strip) ? output.strip : "container"
abort "Guide check failed at #{phase} (#{status.exitstatus})" unless status.success? && output.empty?
puts "PASS paused guide in both languages, reopened accounts, empty grant review and return to schedules"
