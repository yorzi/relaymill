# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

abort "Usage: ruby test/upgrade/packaged_due.rb IMAGE_ID" unless ARGV.one?
image = ARGV.first
platform = PackagedUpgrade.platform(image)
script = <<~'SH'
  umask 077
  root=/tmp/due-drill
  mkdir -p "$root/stores"
  tar -xf - -C "$root"
  export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
  for phase in hold reopen; do
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$phase" "$1" 3>"$root/result" > "$root/probe.log" 2>&1 || exit 12
    cat "$root/result"
  done
SH

%w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].each do |flag|
  payload = PackagedUpgrade.pack_files(
    "probe.rb" => File.binread(File.join(__dir__, "dispatch_due.rb")),
    "sequence_fixture.rb" => File.binread(File.join(__dir__, "../support/sequence_fixture.rb")),
    "submission_hold.rb" => File.binread(File.join(__dir__, "submission_hold.rb")),
    "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
  )
  output, _, status = PackagedUpgrade.isolated(image, platform, script, payload, "due-drill", flag)
  stage = { 11 => "prepare", 12 => "probe" }.fetch(status.exitstatus, "container")
  abort "Packaged due work failed for #{flag} (#{stage})" unless status.success?
  abort "Incomplete due work check for #{flag}" unless output == "hold #{flag}\nreopen #{flag}\n"
  puts "PASS #{platform} #{flag} held scans, withdrawal, expired step and one waiting claim without submission"
end
