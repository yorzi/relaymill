# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

# The browser only receives public image assets and stripped consent pages.
# Replay its non-secret selections in a second clean boot with fresh sessions.
module PackagedConsent
  SCRIPT = <<~'SH'
    umask 077
    root=/tmp/consent
    mkdir -p "$root/stores"
    tar -xf - -C "$root"
    export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
    export RELAYMILL_MCP_ORIGIN=https://localhost
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$1" > "$root/check.log" 2>&1 || {
      if [ -f "$root/stage" ]; then cat "$root/stage"; fi
      exit 12
    }
    grep -qx "PASS $1" "$root/check.log" || exit 13
    if [ "$1" = pages ]; then cat "$root/pages.json"; fi
  SH

  def self.boot(image, platform, phase, extra = {})
    files = {
      "probe.rb" => File.binread(File.join(__dir__, "consent_workspace.rb")),
      "consent_check.rb" => File.binread(File.join(__dir__, "consent_check.rb")),
      "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
    }.merge(extra)
    output, _, status = PackagedUpgrade.isolated(image, platform, SCRIPT, PackagedUpgrade.pack_files(files), "consent", phase)
    unless status.success?
      stage = %w[login register authorize assets decision exchange tools revoke final].include?(output) ? output : "container"
      abort "Packaged consent failed during #{phase} (#{stage}, #{status.exitstatus})"
    end
    output
  end

  def self.run(image)
    platform = PackagedUpgrade.platform(image)
    pages = boot(image, platform, "pages")
    path = File.join(__dir__, "consent_workspace.mjs")
    choices, _, status = Open3.capture3("node", path, stdin_data: pages, binmode: true)
    if status.exitstatus == 16
      abort "Packaged consent retained both optional operations after switching workspaces"
    end
    abort "Packaged consent failed in offline Chromium" unless status.success? && choices.bytesize.between?(1, 512)
    puts "PASS #{platform} packaged JavaScript cleared both optional operations and updated both language previews"
    result = boot(image, platform, "verify", "choices.json" => choices)
    abort "Unexpected verification output" unless result.empty?
    puts "PASS two fresh native registrations and S256 exchanges matched the browser selections, workspace and tools"
    puts "PASS revoked both grants with dispatch paused, no approvals, jobs or deliveries"
  end
end

abort "Usage: ruby test/upgrade/packaged_consent.rb IMAGE_ID" unless ARGV.one?
PackagedConsent.run(ARGV.first)
