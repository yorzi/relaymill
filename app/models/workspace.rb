class Workspace < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :llm_settings, dependent: :destroy
  validates :name, presence: true

  def configure_model!(provider:, model:, api_key: nil)
    with_lock do
      preset = llm_settings.find_or_initialize_by(provider: provider)
      preset.active = true if preset.new_record? && !llm_settings.exists?
      preset.model = model
      preset.api_key = api_key if api_key.present?
      preset.save!
      preset
    end
  end

  def select_model!(provider)
    with_lock do
      preset = llm_settings.find_by!(provider: provider)
      llm_settings.where(active: true).where.not(id: preset.id).update_all(active: false)
      preset.update!(active: true)
    end
  end
end
