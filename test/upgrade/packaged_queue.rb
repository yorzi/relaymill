# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

# Each boot receives only the four closed synthetic stores from the last one.
# The runner retains the reference fingerprint outside both versions.
module PackagedQueue
  SCRIPT = <<~'SH'
    umask 077
    root=/tmp/queue-drill
    mkdir -p "$root/stores"
    tar -xf - -C "$root"
    export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
    if [ "$1" = reverse ]; then
      bin/rails db:migrate:down:queue VERSION=20261217010000 > "$root/migrate.log" 2>&1 || exit 11
    else
      bin/rails db:prepare > "$root/migrate.log" 2>&1 || exit 11
    fi
    bundle exec ruby "$root/probe.rb" "$1" > "$root/check.log" 2>&1 || exit 12
    grep -Ex "queue $1 [0-9a-f]{64}" "$root/check.log" >&2 || exit 13
    cd "$root/stores"
    for store in production_*.sqlite3; do
      test ! -s "$store-wal" && test ! -s "$store-journal" || exit 14
    done
    tar -cf - production_primary.sqlite3 production_queue.sqlite3 production_cache.sqlite3 production_cable.sqlite3
  SH

  def self.run(previous, candidate)
    abort "Expected two distinct images" if previous == candidate
    platform = PackagedUpgrade.platform(previous)
    abort "Different image platforms" unless PackagedUpgrade.platform(candidate) == platform
    files = {
      "probe.rb" => File.binread(File.join(__dir__, "queue_index.rb")),
      "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n"
    }
    reference = nil
    %w[seed upgrade restart reverse fallback reapply].each do |phase|
      image = %w[seed fallback].include?(phase) ? previous : candidate
      output, fingerprint = boot(image, platform, phase, files)
      reference ||= fingerprint
      abort "Queue rows changed during #{phase}" unless reference == fingerprint
      files.merge!(PackagedUpgrade.unpack_stores(output))
      puts "PASS packaged queue #{phase}"
    end
    puts "PASS #{platform} 55500 jobs, 45500 ready and 5000 claimed unchanged through six paused boots"
  end

  def self.boot(image, platform, phase, files)
    input = PackagedUpgrade.pack_files(files)
    output, log, status = PackagedUpgrade.isolated(image, platform, SCRIPT, input, "queue-drill", phase)
    unless status.success?
      step = { 11 => "migration", 12 => "probe", 13 => "result", 14 => "checkpoint" }.fetch(status.exitstatus, "container")
      abort "Packaged queue failed during #{phase} (#{step})"
    end
    markers = log.lines.grep(/\Aqueue #{phase} [0-9a-f]{64}\n\z/)
    abort "Missing or ambiguous queue result" unless markers.one?
    [ output, markers.first.split.last ]
  end
end
