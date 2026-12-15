class LlmSetting < ApplicationRecord
  PROVIDERS = { "openai" => "OpenAI", "anthropic" => "Anthropic" }.freeze
  MODEL_ID = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]*\z/

  belongs_to :workspace
  encrypts :api_key

  normalizes :model, with: ->(value) { value.strip }

  validates :provider, inclusion: { in: PROVIDERS.keys }, uniqueness: { scope: :workspace_id }
  validates :model, presence: true, length: { maximum: 255 }, format: { with: MODEL_ID }
  validates :api_key, presence: true, length: { maximum: 4096 }
end
