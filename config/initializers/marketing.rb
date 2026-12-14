# Do not load a real sending profile into tests or local development.
config = Rails.application.config.x
config.ses_marketing = Rails.env.production? ? Rails.application.credentials.fetch(:ses_marketing, {}) : {}
config.smtp_channels = Rails.env.production? ? Rails.application.credentials.fetch(:smtp_channels, {}) : {}
config.password_recovery = Rails.env.production? ? Rails.application.credentials.fetch(:password_recovery, {}) : {}
