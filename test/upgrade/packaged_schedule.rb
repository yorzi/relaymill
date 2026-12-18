# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

# Separate containers for each hold. The second Rails process in each
# container sees only the four temporary stores from its own first boot.
abort "Usage: ruby test/upgrade/packaged_schedule.rb IMAGE_ID" unless ARGV.size == 1
image = ARGV.first
platform = PackagedUpgrade.platform(image)
script = <<~'SH'
  umask 077
  root=/tmp/schedule-check
  mkdir -p "$root/stores"
  tar -xf - -C "$root"
  export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
  for phase in hold reopen; do
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$phase" "$1" > "$root/check.log" 2>&1 || exit 12
    grep -qx "PASS $phase" "$root/check.log" || exit 13
  done
SH
%w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].each do |flag|
  payload = PackagedUpgrade.pack_files(
    "probe.rb" => File.binread(File.join(__dir__, "schedule_hold.rb")),
    "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
  )
  output, _, status = PackagedUpgrade.isolated(image, platform, script, payload, "schedule-check", flag)
  stage = { 11 => "prepare", 12 => "probe", 13 => "result" }.fetch(status.exitstatus, "container")
  abort "Packaged schedule check failed for #{flag} (#{stage})" unless status.success? && output.empty?
  puts "PASS #{platform} #{flag} held during consent check, reopened, one withdrawal, one claim, no attempts"
end
