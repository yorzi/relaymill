# frozen_string_literal: true

require "digest"
require "open3"
require "sqlite3"

# Each Rails process has exited. Compare each later snapshot with the
# original schedule before a tracking revocation or topic withdrawal.
phase = ARGV.fetch(0)
raise unless %w[hold revoke withdraw].include?(phase) && Dir.pwd == "/rails" && __dir__ == "/tmp/schedule-check"
raise unless ENV["RELAYMILL_PAUSE_DISPATCH"] == "1" && ENV["RELAYMILL_STORAGE_DIR"] == "#{__dir__}/stores"

older = "#{__dir__}/before.sqlite3"
newer = "#{__dir__}/#{phase}.sqlite3"
SQLite3::Database.open("#{__dir__}/stores/production_primary.sqlite3", readonly: true) do |db|
  db.execute("VACUUM INTO ?", [ phase == "hold" ? older : newer ])
end

unless phase == "hold"
  tool = "/rails/lib/relay_mill/compare-mcp-access"
  raise unless File.executable?(tool) && !File.symlink?(tool)

  fingerprints = -> { [ newer, older ].map { |path| Digest::SHA256.file(path).hexdigest } }
  before = fingerprints.call
  compare = lambda do |*flags, reverse: false|
    files = reverse ? [ older, newer ] : [ newer, older ]
    out, err, status = Open3.capture3(RbConfig.ruby, tool, "--delivery-review", *flags, *files)
    raise unless err.empty? && out.include?("Keep dispatch paused") && fingerprints.call == before

    [ status.exitstatus, out.lines(chomp: true) ]
  end

  code, ordinary = compare.call
  raise unless code == 0 && ordinary.include?("deliveries source_only=0 review_only=0 changed=0")

  if ARGV[1] == "scopes"
    [ false, true ].each do |reverse|
      code, scopes = compare.call("--include-suppressions", "--compare-scopes", reverse:)
      extra = phase == "withdraw" ? 1 : 0
      raise unless code == extra && scopes.include?("address_block_scopes source_only=0 review_only=0 reason_changed=0")
      counts = reverse ? "source_only=0 review_only=#{extra}" : "source_only=#{extra} review_only=0"
      %w[address_withdrawal_scopes contact_withdrawal_scopes].each do |key|
        raise unless scopes.include?("#{key} #{counts}")
      end
    end
  end

  code, extended = compare.call("--explain-updates", "--include-suppressions")
  if phase == "revoke"
    raise unless code == 0 && extended.include?("suppressions source_only=0 review_only=0 changed=0")
    code, details = compare.call("--explain-updates", "--include-suppressions", "--include-consents")
    expected = [
      "channel_identities source_only=0 review_only=0 changed=0",
      "marketing_permissions source_only=0 review_only=0 changed=0",
      "tracking_consents source_only=0 review_only=0 changed=1",
      "consent_updates timestamps_only=0 decision_changed=1",
      "contact_deletions source_only=0 review_only=0 changed=0"
    ]
    raise unless code == 1 && (expected - details).empty?
  else
    expected = [
      "deliveries source_only=0 review_only=0 changed=0",
      "delivery_attempts source_only=0 review_only=0 changed=0",
      "address_suppressions source_only=0 review_only=0 changed=0",
      "suppressions source_only=1 review_only=0 changed=0",
      "contact_topic_opt_outs source_only=1 review_only=0 changed=0",
      "address_withdrawal_updates timestamps_only=0 decision_changed=0",
      "contact_withdrawal_updates timestamps_only=0 decision_changed=0"
    ]
    raise unless code == 1 && (expected - extended).empty?
  end
end
puts "PASS #{phase}"
