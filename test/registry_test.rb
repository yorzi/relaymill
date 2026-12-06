# frozen_string_literal: true

require_relative "../config/environment"
require "rails/test_help"

class RegistryTest < ActiveSupport::TestCase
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
