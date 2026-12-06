class Workspace < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :llm_settings, dependent: :destroy
  validates :name, presence: true

  def configure_model!(provider:, model:, api_key: nil)
    with_lock do
      preset = llm_settings.find_or_initialize_by(provider: provider)
      preset.model = model
      preset.api_key = api_key if api_key.present?
      preset.save!
      preset
    end
  end
end
