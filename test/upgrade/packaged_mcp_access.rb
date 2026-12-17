# frozen_string_literal: true

require "securerandom"
require_relative "packaged"

# Five independent, offline boots. Only synthetic SQLite copies travel from
# one phase to the next. Keep them in memory and never mount a host directory.
module PackagedMcpAccess
  STORES = %w[primary queue cache cable].map { |role| "production_#{role}.sqlite3" }.freeze
  SCRIPT = <<~'SH'
    umask 077
    root=/tmp/access
    mkdir -p "$root/stores" "$root/capture"
    tar -xf - -C "$root"
    export HOME=/tmp RELAYMILL_KEY_FILE="$root/instance.keys" RELAYMILL_STORAGE_DIR="$root/stores"
    export RELAYMILL_MCP_ORIGIN=https://localhost
    bin/rails db:prepare > "$root/prepare.log" 2>&1 || exit 11
    bundle exec ruby "$root/probe.rb" "$1" "$2" > "$root/check.log" 2>&1 || exit 12
    grep -qx "PASS $1" "$root/check.log" || exit 13
    case "$1" in
      seed|upgrade|fallback)
        cd "$root/capture"
        tar -cf - production_primary.sqlite3 production_queue.sqlite3 production_cache.sqlite3 production_cable.sqlite3
        ;;
    esac
  SH

  def self.run(previous, candidate, probe, mode)
    abort "Expected two distinct images" if previous == candidate
    platform = PackagedUpgrade.platform(previous)
    abort "Different image platforms" unless PackagedUpgrade.platform(candidate) == platform
    files = { "probe.rb" => File.binread(probe), "instance.keys" => Array.new(4) { SecureRandom.hex(32) }.join("\n") + "\n" }
    original = check(previous, platform, "seed", files, mode)
    revoked = check(candidate, platform, "upgrade", files.merge(original), mode)
    check(candidate, platform, "restart", files.merge(revoked), mode)
    reconciled = check(previous, platform, "fallback", files.merge(original), mode)
    check(previous, platform, "reconciled", files.merge(reconciled), mode)
    if mode == "tool-lists"
      puts "PASS #{platform} callable methods matched selected grants, scheduling revoked and fallback reconciled, no delivery"
    elsif mode == "choices"
      puts "PASS #{platform} four stores, submission retained, scheduling revoked, pending code and session closed after fallback, no delivery"
    else
      puts "PASS #{platform} four stores, old rights unchanged, revocations and sign-out persisted after fallback, no jobs or delivery"
    end
  end

  def self.check(image, platform, phase, files, mode)
    input = StringIO.new(+"".b)
    Gem::Package::TarWriter.new(input) do |tar|
      files.each do |name, data|
        tar.add_file_simple(name, 0o600, data.bytesize) { |entry| entry.write(data) }
      end
    end
    output, _, status = PackagedUpgrade.isolated(image, platform, SCRIPT, input.string, "access-check", phase, mode)
    unless status.success?
      step = { 11 => "prepare", 12 => "probe", 13 => "result" }.fetch(status.exitstatus, "container")
      abort "Packaged access check failed during #{phase} (#{step})"
    end
    stores = {}
    if %w[seed upgrade fallback].include?(phase)
      pending = STORES.dup
      Gem::Package::TarReader.new(StringIO.new(output)) do |tar|
        tar.each do |entry|
          abort "Unexpected store" unless entry.file? && pending.delete(entry.full_name)
          data = entry.read
          abort "Invalid store" unless data.start_with?("SQLite format 3\0")
          stores["stores/#{entry.full_name}"] = data
        end
      end
      abort "Missing store" unless pending.empty?
    else
      abort "Unexpected output" unless output.empty?
    end
    puts "PASS packaged #{phase}"
    stores
  end
end
