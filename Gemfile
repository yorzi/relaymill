source "https://rubygems.org"
ruby file: ".ruby-version"

gem "rails", "~> 8.1.4", ">= 8.1.4.1"
gem "json", "~> 3.2" # RFC 8785 canonical approval fingerprints
gem "liquid", "~> 5.5", require: false
gem "commonmarker", "~> 2.0", require: false
gem "premailer", "~> 1.0", require: false
gem "sqlite3", "~> 2.10"
gem "bcrypt", "~> 3.1"
gem "rack-attack", "~> 6.8"
gem "propshaft"
gem "puma", "~> 8.1"
gem "vite_rails", "~> 3.11"
gem "tailwindcss-rails", "~> 4.0"
gem "turbo-rails", "~> 2.0"
gem "solid_queue"
gem "solid_cache"
gem "solid_cable"
gem "rails_ai_admin", "1.0.0.rc1"
gem "ruby_llm", "~> 2.2", require: false
gem "mcp", "1.13.1", require: false
gem "doorkeeper", "5.9.10"
gem "aws-sdk-sesv2", "~> 1", require: false
gem "aws-sdk-s3", "1.245.2", require: false
gem "mail", "~> 2.9", require: false
gem "net-smtp", "~> 0.5.2", require: false
group :test do
  gem "minitest"
  gem "webmock", require: false
  gem "selenium-webdriver", require: false
end

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "rubocop-rails-omakase", require: false
end
