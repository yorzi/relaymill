require_relative "../config/environment"
require "rails/test_help"
require_relative "support/test_log_audit"
require "webmock/minitest"

class ModelSettingsFlowTest < ActionDispatch::IntegrationTest
  setup do
    password = SecureRandom.hex(24)
    user = User.create!(email_address: "workspace-admin@example.test", password: password)
    @workspace = Workspace.create!(name: "Synthetic workspace")
    @membership = @workspace.memberships.create!(user: user, role: "admin")
    @other = Workspace.create!(name: "Other workspace")
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: password, authenticity_token: csrf_token }
    follow_redirect!
    assert_select "a[href=?]", workspace_model_settings_path(@workspace)
    @token = csrf_token
  end

  test "workspace administrator saves, reads and rotates a preset" do
    key = SecureRandom.hex(24)
    TestLogAudit.watch(:model_api_key, key)
    save_settings(@workspace, key)
    assert_response :redirect
    follow_redirect!
    assert_select "input[value=?]", "synthetic-model"
    refute_includes response.body, key
    preset = @workspace.llm_settings.sole
    assert_equal key, preset.api_key
    save_settings(@workspace, "", model: "renamed")
    assert_equal key, preset.reload.api_key
    assert_equal "renamed", preset.model
    save_settings(@workspace, "replacement", model: "")
    assert_response :unprocessable_content
    assert_equal key, preset.reload.api_key
    replacement = SecureRandom.hex(24)
    TestLogAudit.watch(:model_api_key, replacement)
    save_settings(@workspace, replacement)
    assert_equal replacement, preset.reload.api_key
  end

  test "a URL in place of a model cannot replace a working preset" do
    key = SecureRandom.hex(24)
    save_settings(@workspace, key)
    assert_response :redirect
    save_settings(@workspace, SecureRandom.hex(24), model: "http://169.254.169.254/latest/meta-data")
    assert_response :unprocessable_content
    assert_equal "synthetic-model", @workspace.llm_settings.sole.model
    assert_equal key, @workspace.llm_settings.sole.api_key
    WebMock.assert_not_requested :any, /.*/
  end

  test "each settings route checks active workspace and current role" do
    get workspace_model_settings_path(@other)
    assert_response :not_found
    save_settings(@other, SecureRandom.hex(24))
    assert_response :not_found
    post check_workspace_model_setting_path(@other, "openai"), params: { authenticity_token: @token }
    assert_response :not_found
    @membership.update!(role: "viewer")
    get workspace_model_settings_path(@workspace)
    assert_response :forbidden
    save_settings(@workspace, SecureRandom.hex(24))
    assert_response :forbidden
    post check_workspace_model_setting_path(@workspace, "openai"), params: { authenticity_token: @token }
    assert_response :forbidden
    assert_empty LlmSetting.all
  end

  test "selects a single default among saved workspace presets" do
    save_settings(@workspace, SecureRandom.hex(24))
    assert @workspace.llm_settings.sole.active?
    @workspace.configure_model!(provider: "anthropic", model: "synthetic", api_key: SecureRandom.hex(24))
    path = select_workspace_model_setting_path(@workspace, "anthropic")
    2.times do
      patch path, params: { authenticity_token: @token }
      assert_response :redirect
      assert_equal "anthropic", @workspace.llm_settings.where(active: true).sole.provider
    end
    patch select_workspace_model_setting_path(@workspace, "absent"), params: { authenticity_token: @token }
    assert_response :not_found
    patch select_workspace_model_setting_path(@other, "anthropic"), params: { authenticity_token: @token }
    assert_response :not_found
    @membership.update!(role: "viewer")
    patch select_workspace_model_setting_path(@workspace, "openai"), params: { authenticity_token: @token }
    assert_response :forbidden
    assert_equal "anthropic", @workspace.llm_settings.where(active: true).sole.provider
  end

  private

  def csrf_token
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def save_settings(workspace, key, model: "synthetic-model")
    patch workspace_model_setting_path(workspace, "openai"),
      params: { setting: { model: model, api_key: key }, authenticity_token: @token }
  end
end
