# frozen_string_literal: true

require "json"

module PreviewNpm
  # npm can return success after dropping a failed optional download. The
  # glibc bindings are required by this build, even on a different host CPU.
  def self.prefetch(root, cpu, cache)
    packages = JSON.parse(File.read(File.join(root, "package-lock.json"))).fetch("packages")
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
