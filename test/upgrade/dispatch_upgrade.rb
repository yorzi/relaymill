# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

module DispatchUpgrade
  # The restart and fallback both start from the upgrade checkpoint.
  # Neither branch may substitute its later jobs for the other's.
  STEPS = [
    [ "seed",     "previous",  "live",     0, 61 ],
    [ "upgrade",  "candidate", "live",    61,  3 ],
    [ "restart",  "candidate", "live",     3,  3 ],
    [ "fallback", "previous",  "restored", 3, 61 ],
    [ "reapply",  "candidate", "restored", 61, 3 ]
  ].freeze

  def self.exercise
    background = nil
    pending = {}
    STEPS.each do |phase, version, branch, before, after|
      line = yield phase, version, branch
      result = line.match(/\Ascan #{phase} #{before} #{after} ([a-f0-9]{64}) ([a-f0-9]{64}) ([a-f0-9]{64})\n\z/)
      abort "Incomplete dispatch check during #{phase}" unless result
      rows, incoming, outgoing = result.captures
      background ||= rows
      abort "Other queue rows changed during #{phase}" unless rows == background
      if phase != "seed" && incoming != pending.fetch(branch)
        abort "Pending scans changed before #{phase}"
      end
      pending[branch] = outgoing
      pending["restored"] = outgoing if phase == "upgrade"
      puts "PASS #{phase} pending #{before} to #{after}"
    end
    puts "PASS four closed stores, 45000 waiting and 5000 claimed background jobs, no deliveries"
  end

  SCRIPT = <<~'SH'
    umask 077
    root=/tmp/dispatch-drill
    mkdir -p "$root/stores"
    tar -xf - -C "$root"
    export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
    bin/rails db:prepare > "$root/migrate.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$1" 3>"$root/result" > "$root/probe.log" 2>&1 || exit 12
    cat "$root/result" >&2
    cd "$root/stores"
    for store in production_*.sqlite3; do
      test ! -s "$store-wal" && test ! -s "$store-journal" || exit 13
    done
    tar -cf - production_primary.sqlite3 production_queue.sqlite3 production_cache.sqlite3 production_cable.sqlite3
  SH

  def self.images(previous, candidate)
    abort "Expected two distinct images" if previous == candidate
    platform = PackagedUpgrade.platform(previous)
    abort "Different image platforms" unless PackagedUpgrade.platform(candidate) == platform
    puts "previous #{previous} #{platform}", "candidate #{candidate} #{platform}"
    images = { "previous" => previous, "candidate" => candidate }
    files = {
      "probe.rb" => File.binread(File.join(__dir__, "dispatch_scan.rb")),
      "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
    }
    stores = { "live" => {} }
    exercise do |phase, version, branch|
      input = PackagedUpgrade.pack_files(files.merge(stores.fetch(branch)))
      output, result, status = PackagedUpgrade.isolated(images.fetch(version), platform, SCRIPT, input, "dispatch-drill", phase)
      unless status.success?
        step = { 11 => "preparation", 12 => "probe", 13 => "checkpoint" }.fetch(status.exitstatus, "container")
        abort "Packaged dispatch check failed during #{phase} (#{step})"
      end
      # Only extract the four closed databases. The next container gets
      # its own tar, and can never write to this retained checkpoint.
      stores[branch] = PackagedUpgrade.unpack_stores(output).freeze
      stores["restored"] = stores.fetch(branch) if phase == "upgrade"
      result
    end
  end
end
