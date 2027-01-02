# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"

class RegistryTest < ActiveSupport::TestCase
  test "built in skills have matching package names and two complete language sections" do
    packages = Rails.root.glob("lib/relay_mill/skills/*/SKILL.md")
    assert_equal 4, packages.size
    packages.each do |path|
      name = path.parent.basename.to_s
      markdown = RelayMill::Skills::Registry.fetch(name)
      assert_predicate markdown, :frozen?
      assert_equal path.read, markdown
      _, metadata, body = markdown.split(/^---\n/, 3)
      header = YAML.safe_load(metadata)
      assert_equal name, header.fetch("name")
      assert_match(/\A[a-z][a-z0-9-]{0,63}\z/, name)
      assert_match(/[a-z].*\p{Han}/, header.fetch("description"))
      english, chinese = body.split("## 简体中文", 2)
      assert_includes english, "## English"
      assert_includes english, "human"
      assert_includes chinese, "人工"
      refute_match(/\b(?:request_broadcast_approval|schedule_broadcast)\b/, body)
    end
  end

  test "extensions in different categories can use the same name independently" do
    registries = [ RelayMill::Senders::Registry, RelayMill::Channels::Registry,
      RelayMill::Connectors::Registry, RelayMill::Skills::Registry ]
    extensions = registries.map { Object.new }

    registries.zip(extensions).each { |registry, extension| registry.register(:s0_fixture, extension) }
    registries.zip(extensions).each do |registry, extension|
      assert_same extension, registry.fetch("s0_fixture")
      assert_same extension, registry.register("s0_fixture", extension)
      assert_raises(ArgumentError) { registry.register(:s0_fixture, Object.new) }
      assert_same extension, registry.fetch(:s0_fixture)
      assert_raises(KeyError) { registry.fetch(:unknown_fixture) }
    end
  end
end
