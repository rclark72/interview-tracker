source "https://rubygems.org"

ruby file: ".tool-versions"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4", ">= 8.1.4.1"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"
# Background jobs, backed by Redis [https://sidekiq.org]
gem "sidekiq", "~> 8.0"
# Reads the Inboxes over IMAP (read-only)
gem "net-imap", "~> 0.6"
# Parses message headers and, later, MIME bodies
gem "mail", "~> 2.9"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  gem "rspec-rails", "~> 8.0"
end

group :test do
  # Blocks real network access in specs
  gem "webmock"

  # Drive headless Chrome for system specs, with no chromedriver
  gem "capybara"
  gem "cuprite"
end

group :development do
  # Runs the Procfile: web, Sidekiq and Redis
  gem "foreman", require: false

  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

gem "icalendar", "~> 2.14"
# Reads the sample set's labels.csv in bin/rails replay; no longer a default gem from Ruby 3.4.
gem "csv"

# One client for every LLM provider, with structured output (release one spec, section 8)
gem "ruby_llm", "~> 2.2"
# Checks every LLM answer against the extraction contract's JSON Schema
gem "json_schemer", "~> 2.5"
