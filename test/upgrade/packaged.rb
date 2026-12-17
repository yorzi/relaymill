# frozen_string_literal: true

require "open3"
require "rubygems/package"
require "stringio"

module PackagedUpgrade
  STORES = %w[primary queue cache cable].map { |role| "production_#{role}.sqlite3" }.freeze

  def self.pack_files(files)
    input = StringIO.new(+"".b)
    Gem::Package::TarWriter.new(input) do |tar|
      files.each do |name, data|
        tar.add_file_simple(name, 0o600, data.bytesize) { |entry| entry.write(data) }
      end
    end
    input.string
  end

  def self.unpack_stores(output)
    pending = STORES.dup
    result = {}
    Gem::Package::TarReader.new(StringIO.new(output)) do |tar|
      tar.each do |entry|
        abort "Unexpected store" unless entry.file? && pending.delete(entry.full_name)
        data = entry.read
        abort "Invalid store" unless data.start_with?("SQLite format 3\0")
        result["stores/#{entry.full_name}"] = data
      end
    end
    abort "Missing store" unless pending.empty?
    result
  end

  def self.platform(image)
    abort "Expected a full Core image ID" unless image.match?(/\Asha256:[a-f0-9]{64}\z/)
    endpoint = ENV["DOCKER_HOST"]
    if endpoint.to_s.empty? || !ENV["DOCKER_CONTEXT"].to_s.empty?
      endpoint, status = Open3.capture2("docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}")
      abort "Cannot inspect Docker context" unless status.success?
    end
    abort "Select a local Docker engine" unless endpoint.start_with?("unix://")
    info, status = Open3.capture2("docker", "image", "inspect", "--format", "{{.Id}} {{.Os}}/{{.Architecture}}", image)
    abort "Load the trusted Core image first" unless status.success? && info.strip.match?(/\A#{image} linux\/(amd64|arm64)\z/)
    info.split.last
  end

  def self.isolated(image, platform, script, payload, *arguments)
    Open3.capture3("docker", "run", "--rm", "-i", "--platform", platform,
      "--network", "none", "--pull", "never", "--read-only", "--user", "1000:1000",
      "--security-opt", "no-new-privileges", "--tmpfs", "/tmp:mode=1777",
      "--tmpfs", "/rails/tmp:mode=1777", "--tmpfs", "/rails/log:mode=1777",
      "-e", "RELAYMILL_PAUSE_DISPATCH=1", "--entrypoint", "/bin/sh", image, "-ec", script, *arguments,
      stdin_data: payload, binmode: true)
  end

  def self.run(image, store, keys, probe)
    target = platform(image)
    puts "candidate image: #{image} #{target}"

    # The synthetic seed process has exited. Never transfer the rollback
    # snapshot, a real installation or a writable host directory to the image.
    payload = StringIO.new(+"".b)
    Gem::Package::TarWriter.new(payload) do |tar|
      write = ->(name, data) { tar.add_file_simple(name, 0o600, data.bytesize) { |entry| entry.write(data) } }
      write.call("probe.rb", File.binread(probe))
      write.call("instance.keys", %w[secret_key_base primary_key deterministic_key key_derivation_salt].map { |key| keys.fetch(key) }.join("\n") + "\n")
      %w[primary queue cache cable].each do |role|
        path = File.join(store, "test_#{role}.sqlite3")
        abort "Uncheckpointed #{role} store" if File.size?("#{path}-wal")
        write.call("live/production_#{role}.sqlite3", File.binread(path))
      end
    end

    script = <<~'SH'
      umask 077
      mkdir -p /tmp/upgrade/live
      tar -xf - -C /tmp/upgrade
      export HOME=/tmp RELAYMILL_KEY_FILE=/tmp/upgrade/instance.keys RELAYMILL_STORAGE_DIR=/tmp/upgrade/live
      bin/rails db:prepare >&2
      bundle exec ruby /tmp/upgrade/probe.rb upgrade 3>/tmp/upgrade/event >&2
      bin/rails db:prepare >&2
      bundle exec ruby /tmp/upgrade/probe.rb restart >&2
      cat /tmp/upgrade/event
    SH
    event, log, status = isolated(image, target, script, payload.string)
    abort "Packaged upgrade failed" unless status.success?
    abort "Expected one private withdrawal" unless event.bytesize.between?(1, 2048) && !event.include?("\n")
    puts log.lines.grep(/\A(upgrade|restart): four stores checked/)
    event
  end
end
