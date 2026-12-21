# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

# Use a separate container per hold. Each phase reopens the same four stores.
unless ARGV.size == 1 || (ARGV.size == 2 && %w[--submission --delivery-review --withdrawal-review --consent-review --scope-review].include?(ARGV.last))
  abort "Usage: ruby test/upgrade/packaged_schedule.rb IMAGE_ID [--submission | --delivery-review | --withdrawal-review | --consent-review | --scope-review]"
end
image, option = ARGV
mode = { nil => "schedule", "--submission" => "submission", "--delivery-review" => "delivery",
  "--withdrawal-review" => "withdrawal", "--consent-review" => "consent", "--scope-review" => "scopes" }.fetch(option)
platform = PackagedUpgrade.platform(image)
script = <<~'SH'
  umask 077
  root=/tmp/schedule-check
  mkdir -p "$root/stores"
  tar -xf - -C "$root"
  export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
  phases="hold reopen"
  case "$2" in
    consent|scopes) phases="hold revoke withdraw reopen" ;;
    withdrawal) phases="hold withdraw reopen" ;;
    submission|delivery) phases="$phases insert commit review" ;;
  esac
  for phase in $phases; do
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$phase" "$1" "$2" > "$root/check.log" 2>&1 || {
      result=$?
      if [ "$result" = 16 ]; then exit 16; fi
      echo "$phase"
      exit 12
    }
    grep -qx "PASS $phase" "$root/check.log" || exit 13
    if { [ "$2" = withdrawal ] || [ "$2" = consent ] || [ "$2" = scopes ]; } && [ "$phase" != reopen ]; then
      bundle exec ruby "$root/withdrawal_review.rb" "$phase" "$2" > "$root/comparison.log" 2>&1 || exit 15
      grep -qx "PASS $phase" "$root/comparison.log" || exit 15
    fi
    if [ "$2" = delivery ] && { [ "$phase" = insert ] || [ "$phase" = review ]; }; then
      bundle exec ruby "$root/delivery_review.rb" "$phase" > "$root/comparison.log" 2>&1 || exit 14
      grep -qx "PASS $phase" "$root/comparison.log" || exit 14
    fi
  done
SH
%w[RELAYMILL_PAUSE_DISPATCH RELAYMILL_RESTORE_REVIEW].each do |flag|
  payload = PackagedUpgrade.pack_files(
    "probe.rb" => File.binread(File.join(__dir__, "schedule_hold.rb")),
    "submission_hold.rb" => File.binread(File.join(__dir__, "submission_hold.rb")),
    "withdrawal_review.rb" => File.binread(File.join(__dir__, "withdrawal_review.rb")),
    "delivery_review.rb" => File.binread(File.join(__dir__, "delivery_review.rb")),
    "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
  )
  output, _, status = PackagedUpgrade.isolated(image, platform, script, payload, "schedule-check", flag, mode)
  stage = { 11 => "prepare", 12 => "probe", 13 => "result", 14 => "delivery comparison",
    15 => "withdrawal comparison" }.fetch(status.exitstatus, "container")
  stage = output.strip if status.exitstatus == 12 && %w[hold revoke withdraw reopen insert commit review].include?(output.strip)
  stage = "guide or access list allowed storage" if mode == "scopes" && status.exitstatus == 16
  abort "Packaged schedule check failed for #{flag} (#{stage})" unless status.success? && output.empty?
  if mode == "scopes"
    puts "PASS #{platform} #{flag} checked the restored access link and compared both withdrawal scopes in each direction"
    puts "PASS #{platform} #{flag} guide and access list prohibited storage and kept the scheduled broadcast"
  elsif mode == "consent"
    puts "PASS #{platform} #{flag} image distinguished tracking revocation from topic withdrawal before the first claim"
  elsif mode == "withdrawal"
    puts "PASS #{platform} #{flag} image detected address and contact withdrawals before the first claim"
  elsif mode == "delivery"
    puts "PASS #{platform} #{flag} image compared a waiting claim with one unconfirmed attempt after restart"
  elsif mode == "submission"
    puts "PASS #{platform} #{flag} claim rolled back, committed unknown survived restart, no submission"
  else
    puts "PASS #{platform} #{flag} held during consent check, reopened, one withdrawal, one claim, no attempts"
  end
end
