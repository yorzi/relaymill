class Workspace < ApplicationRecord
  has_many :sequences, dependent: :destroy
  has_many :segments, dependent: :destroy
  has_many :broadcasts, dependent: :destroy
  has_many :contacts, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :channel_accounts, dependent: :destroy
  has_many :llm_settings, dependent: :destroy
  validates :name, presence: true

  def configure_ses!(region:, from_address:, access_key_id: nil, secret_access_key: nil)
    with_lock do
      account = channel_accounts.find_or_initialize_by(provider: "aws_ses")
      if access_key_id.present? || secret_access_key.present?
        account.credentials = { "access_key_id" => access_key_id, "secret_access_key" => secret_access_key }
      end
      account.update!(region: region, from_address: from_address)
      account
    end
  end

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
