# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

# Use fresh synthetic grants in a disconnected copy. Only the public assets
# and the four stripped reference examples pass to the offline browser.
module PackagedReference
  SCRIPT = <<~'SH'
    umask 077
    root=/tmp/broadcast-reference
    mkdir -p "$root/stores"
    tar -xf - -C "$root"
    export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/broadcast_reference.rb" > "$root/check.log" 2>&1 || {
      if [ -f "$root/stage" ]; then cat "$root/stage"; fi
      exit 12
    }
    grep -qx 'PASS bilingual submission and scheduling IDs, separate reviewer, revoked access, no schedule or delivery' "$root/check.log" || exit 13
    cat "$root/examples.json"
  SH

  def self.run(image)
    platform = PackagedUpgrade.platform(image)
    data = PackagedUpgrade.pack_files(
      "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n",
      "broadcast_reference.rb" => File.binread(File.join(__dir__, "broadcast_reference.rb"))
    )
    output, _, status = PackagedUpgrade.isolated(image, platform, SCRIPT, data)
    unless status.success?
      steps = %w[boot stores setup submission pending decision scheduling revocation final]
      stage = steps.include?(output) ? output : "container"
      abort "Packaged reference check failed at #{stage} (#{status.exitstatus})"
    end
    puts "PASS #{platform} separate grants, manual approval by another user, revocation and no scheduling or delivery"
    script = File.join(__dir__, "broadcast_reference.mjs")
    result, _, status = Open3.capture3("node", script, stdin_data: output, binmode: true)
    abort "Offline reference check failed" unless status.success? && result == "verified"
    puts "PASS packaged English and Chinese references at 320px, keyboard, unsaved changes and reload"
  end
end

abort "Usage: ruby test/upgrade/packaged_reference.rb IMAGE_ID" unless ARGV.one?
PackagedReference.run(ARGV.first)
