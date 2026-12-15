# frozen_string_literal: true

require "json"

module PreviewNpm
  PACKAGE_NAME = %r{\A(?:@[\w-][\w.-]*/)?[\w-][\w.-]*\z}
  PACKAGE_VERSION = /\A\d+\.\d+\.\d+(?:-[\w.-]+)?(?:\+[\w.-]+)?\z/

  # Check every platform, including optional packages which npm may skip here.
  # npm ci still validates the downloaded bytes against these digests.
  def self.locked_packages(root)
    manifest = JSON.parse(File.read(File.join(root, "package.json")), allow_duplicate_key: false)
    lock = JSON.parse(File.read(File.join(root, "package-lock.json")), allow_duplicate_key: false)
    packages = lock.fetch("packages")
    groups = %w[dependencies devDependencies optionalDependencies peerDependencies]
    fields = %w[name version engines] + groups
    unless lock["lockfileVersion"] == 3 && packages.fetch("").slice(*fields) == manifest.slice(*fields)
      abort "npm manifest and lockfile disagree"
    end
    declared = groups.flat_map { |key| manifest.fetch(key, {}).keys }
    abort "Missing direct npm dependency" unless declared.all? { |name| packages.key?("node_modules/#{name}") }
    packages.each do |path, entry|
      next if path.empty?
      parts = path.delete_prefix("node_modules/").split("/node_modules/", -1)
      unless entry.is_a?(Hash) && path.start_with?("node_modules/") && parts.any? && parts.all?(PACKAGE_NAME)
        abort "Expected an npm package path"
      end
      name = parts.last
      version = entry["version"]
      unless version.is_a?(String) && PACKAGE_VERSION.match?(version) && !entry["link"] &&
          entry["resolved"] == "https://registry.npmjs.org/#{name}/-/#{name.split('/').last}-#{version}.tgz"
        abort "Expected a versioned npm registry archive"
      end
      integrity = entry["integrity"]
      abort "Expected npm SHA-512 integrity" unless integrity.is_a?(String) &&
        integrity.start_with?("sha512-") && integrity.delete_prefix("sha512-").unpack1("m0").bytesize == 64
    end
    packages
  rescue JSON::ParserError, ArgumentError, KeyError, TypeError
    abort "Invalid npm manifest or lockfile"
  end

  # npm can return success after dropping a failed optional download. The
  # glibc bindings are required by this build, even on a different host CPU.
  def self.prefetch(root, cpu, cache)
    packages = locked_packages(root)
    required = [ "@rolldown/binding-linux-#{cpu}-gnu", "lightningcss-linux-#{cpu}-gnu" ]
    required.each { |name| packages.fetch("node_modules/#{name}").fetch("integrity") }

    3.times do |attempt|
      system("npm", "ci", "--ignore-scripts", "--include=dev", "--include=optional", "--no-audit", "--no-fund",
        "--os=linux", "--cpu=#{cpu}", "--libc=glibc", "--prefer-offline",
        "--cache", cache, chdir: root, exception: true)
      missing = required.reject do |name|
        path = File.join(root, "node_modules", name)
        manifest = File.join(path, "package.json")
        File.file?(manifest) && JSON.parse(File.read(manifest))["version"] == packages.fetch("node_modules/#{name}")["version"] &&
          Dir.glob(File.join(path, "*.node")).any? { |file| File.size?(file) }
      end
      return if missing.empty?
      message = "Missing Linux #{cpu} build dependencies: #{missing.join(", ")}"
      abort message if attempt == 2
      warn "#{message}. Retrying with the isolated cache."
    end
  end
end
