# Do not load a real sending profile into tests or local development.
config = Rails.application.config.x
config.ses_marketing = Rails.env.production? ? Rails.application.credentials.fetch(:ses_marketing, {}) : {}
