# frozen_string_literal: true

require "tmpdir"
require "tempfile"

def measure
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  yield
  Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
end

Dir.chdir(File.expand_path("../..", __dir__))
abort "Run as a standalone script" if defined?(Rails)
ENV["RAILS_ENV"] = "test"
%w[DATABASE_URL PRIMARY_DATABASE_URL QUEUE_DATABASE_URL CACHE_DATABASE_URL CABLE_DATABASE_URL SCHEMA].each { |key| ENV.delete(key) }

Dir.mktmpdir("contact-export-") do |root|
  ENV["RELAYMILL_STORAGE_DIR"] = root
  system("bin/rails", "db:prepare", exception: true)
  require_relative "../../config/environment"
  Rails.logger.level = :warn
  workspace = Workspace.create!(name: "Volume check")
  user = User.create!(email_address: "operator@example.test", password: SecureRandom.hex(18))
  member = workspace.memberships.create!(user: user, role: "admin")
  context = RailsAiAdmin::Context.new(actor: user, tenant: workspace, security_version: "#{member.id}:#{member.updated_at.utc.iso8601(6)}")
  total = 50_005
  total.times.each_slice(500) do |indexes|
    rows = indexes.map { |n| { workspace_id: workspace.id, locale: n.even? ? "en" : "zh-CN", name: "Synthetic reader" } }
    ids = Contact.insert_all!(rows, returning: %w[id]).rows.flatten
    identities = ids.map do |id|
      address = "review-#{id}"
      { workspace_id: workspace.id, contact_id: id, channel_type: "slack", address: address,
        address_digest: ChannelIdentity.digest_for(workspace.id, "slack", address), subscribed: false }
    end
    ChannelIdentity.insert_all!(identities)
  end

  export = ContactExport.request!(context)
  raise "Incorrect total" unless export.total == total
  elapsed = measure do
    10.times { |part| raise "Unexpected stop" unless export.prepare_part!(part) }
    raise "Missing checkpoint" unless export.reload.processed == 5_000
    ContactExportJob.perform_now(export.id, 10)
    raise "Incomplete" unless export.reload.status == "ready" && export.processed == total && export.parts.size == 101
  end

  Tempfile.create(anonymous: true) do |file|
    file.binmode
    download = measure { ContactExport.uncached { export.write_to(file) } }
    file.rewind
    raise "Wrong header" unless file.gets == ContactReport::HEADER.b
    count = 0
    file.each_line do |line|
      count += 1
      language = count.odd? ? "en" : "zh-CN"
      raise "Incorrect row" unless line.match?(/\A#{count},#{language},\d{4}-\d{2},0,0,1,0,0,0,0,0\r\n\z/)
    end
    raise "Missing rows" unless count == total
    puts "PASS #{count} synthetic contacts, #{export.parts.size} batches, resumed at 5000, #{file.size} bytes"
    puts format("Prepare %.3fs, write %.3fs (local job and disk only)", elapsed, download)
  end
ensure
  ActiveRecord::Base.connection_handler.clear_all_connections! if defined?(ActiveRecord::Base)
end
