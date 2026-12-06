class LlmSetting < ApplicationRecord
  PROVIDERS = { "openai" => "OpenAI", "anthropic" => "Anthropic" }.freeze

  belongs_to :workspace
  encrypts :api_key

  normalizes :model, with: ->(value) { value.strip }

  validates :provider, inclusion: { in: PROVIDERS.keys }, uniqueness: { scope: :workspace_id }
  validates :model, presence: true, length: { maximum: 255 }
  validates :api_key, presence: true, length: { maximum: 4096 }
end
