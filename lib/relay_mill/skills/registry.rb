# frozen_string_literal: true

module RelayMill
  module Skills
    Registry = ExtensionRegistry.new.tap do |registry|
      BUILTIN_NAMES.each do |name|
        registry.register(name, File.read(File.join(__dir__, name, "SKILL.md"), encoding: "UTF-8").freeze)
      end
    end
  end
end
