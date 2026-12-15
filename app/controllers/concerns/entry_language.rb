module EntryLanguage
  extend ActiveSupport::Concern

  included do
    around_action :use_entry_language
    helper_method :entry_options, :alternate_locale
  end

  private

  def use_entry_language(&action)
    no_store
    I18n.with_locale(params[:locale] == "zh-CN" ? :"zh-CN" : :en, &action)
  end

  def entry_options
    I18n.locale == :en ? {} : { locale: I18n.locale }
  end

  def alternate_locale
    I18n.locale == :en ? "zh-CN" : "en"
  end
end
