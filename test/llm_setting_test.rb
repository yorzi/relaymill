require_relative "../config/environment"
require "rails/test_help"

class LlmSettingTest < ActiveSupport::TestCase
  setup do
    @workspace = Workspace.create!(name: "One")
    @key = SecureRandom.hex(24)
  end

  test "encrypts the credential at rest and filters it from diagnostics" do
    setting = @workspace.llm_settings.create!(provider: "openai", model: " synthetic-model ", api_key: @key)
    assert setting.encrypted_attribute?(:api_key)
    refute_includes setting.ciphertext_for(:api_key), @key
    assert_equal @key, setting.reload.api_key
    assert_equal "synthetic-model", setting.model
    refute_includes setting.inspect, @key
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ llm_setting: { api_key: "[FILTERED]" } }, filter.filter(llm_setting: { api_key: @key }))
  end

  test "each workspace owns its own setting per provider" do
    other = Workspace.create!(name: "Two")
    attributes = { provider: "openai", model: "synthetic-model", api_key: @key }
    setting = @workspace.llm_settings.create!(attributes)
    other_setting = other.llm_settings.create!(attributes)
    refute @workspace.llm_settings.exists?(other_setting.id)
    refute_equal setting.ciphertext_for(:api_key), other_setting.ciphertext_for(:api_key)
    assert_raises(ActiveRecord::RecordNotUnique) do
      @workspace.llm_settings.insert_all!([ attributes ], record_timestamps: true)
    end
    assert_equal 1, @workspace.llm_settings.count
  end

  test "requires a supported preset, model and credential" do
    setting = @workspace.llm_settings.build(provider: "custom", model: " ")
    refute setting.valid?
    assert_equal %i[api_key model provider], setting.errors.attribute_names.sort
  end
end
