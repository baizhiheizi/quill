# frozen_string_literal: true

source "https://rubygems.org"

ruby "~> 4"

# Bundle edge Rails instead: gem 'rails', github: 'rails/rails'
gem "rails"

# json 3 dropped the positional options hash that Rails 8.1.3.1 passed to
# JSON.parse(source, options) (see #2125 / #2130). Rails >= 8.1.4 calls
# JSON.parse(source, **options), so json 3 is fine; keep Rails >= 8.1.4.
gem "json"

gem "pg"
gem "sqlite3"

# A performance dashboard for Postgres
gem "pghero"

# Use Puma as the app server
gem "puma"

# Deliver assets for Rails
gem "propshaft"

# Use Turbo in your Ruby on Rails app
gem "turbo-rails"

# Use Stimulus in your Ruby on Rails app
gem "stimulus-rails"

# Bundle and process CSS [https://github.com/rails/cssbundling-rails]
gem "cssbundling-rails"

# Bundle and transpile JavaScript in Rails with esbuild, rollup.js, or Webpack.
gem "jsbundling-rails"

# Build JSON APIs with ease. Read more: https://github.com/rails/jbuilder
gem "jbuilder"

# Use Active Model has_secure_password
gem "bcrypt"

# A simple API wrapper for Mixin Network in Ruby
gem "mixin_bot"

# S3 active storage service
gem "aws-sdk-s3", require: false

# Use Active Storage variant
gem "image_processing"

# Modern rich text editor for Action Text
gem "lexxy"

# URI parsing and normalization (used for profile and payment URLs in production)
gem "addressable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Required explicitly under Bundler on Ruby 4.0/4.1+ (no longer default gems;
# tsort was promoted to a bundled gem in Ruby 4.1.0)
gem "benchmark"
gem "cgi"
gem "mutex_m"
gem "tsort"

# AASM - State machines for Ruby classes (plain Ruby, ActiveRecord, Mongoid)
gem "aasm"

# AASM's :after_commit callbacks delegate to this (silences its race-condition
# deprecation warning); kept even though nothing requires it directly.
gem "after_commit_everywhere"

# Store different kinds of actions (Like, Follow, Star, Block, etc.) in a single table via ActiveRecord Polymorphic Associations.
gem "action-store"

# Object-based searching. http://ransack-demo.herokuapp.com
gem "ransack"

# Ruby gem for reporting errors to honeybadger.io
# gem 'honeybadger', '~> 4.8'

# Notifications for Ruby on Rails applications
gem "noticed", "~> 3.3"

# Centralization of locale data collection for Ruby on Rails.
gem "rails-i18n"

# Rack middleware for blocking & throttling abusive requests
gem "rack-attack"

# The ultimate pagination ruby gem
gem "pagy"

# Config helps you easily manage environment specific settings in an easy and usable manner.
gem "config"

# httprb client used by Mixpay::Client
gem "http"

# Tracking ⚠️ exceptions for Rails application and store them in database.
gem "exception-track"

# kramdown is a fast, pure Ruby Markdown superset converter, using a strict syntax definition and supporting several common extensions.
gem "kramdown"
gem "kramdown-parser-gfm"

# FastImage finds the size or type of an image given its uri by fetching as little as needed
gem "fastimage"

# compact language detection in ruby
gem "cld", github: "jtoy/cld"

# Enumerated attributes with I18n and ActiveRecord/Mongoid support
gem "enumerize"

# Mailjet official Ruby GEM#
gem "mailjet"

# Do some browser detection with Ruby. Includes ActionController integration.
gem "browser"

# A Ruby gem to transform HTML into PDFs, PNGs or JPEGs using Google Puppeteer/Chromium
# grover 2.0.1 caps required_ruby_version at < 4.1.0; lift the upper bound with
# Bundler 4.1's `override` until Studiosity/grover#320 is released.
override "grover", required_ruby_version: :ignore_upper
gem "grover"

# A Ruby library that encodes QR Codes
gem "rqrcode"

# Rails Plugin that tracks impressions and page views
gem "impressionist", github: "charlotte-ruby/impressionist"

# Twitter OAuth 2.0 Client Library in Ruby
gem "twitter_oauth2"

# Standard OAuth middleware and Mixin strategy
gem "omniauth"
gem "omniauth-rails_csrf_protection"
gem "omniauth-mixin", github: "an-lee/omniauth-mixin"

gem "solid_queue"
gem "mission_control-jobs"

gem "solid_cache"

group :development, :test do
  # Start debugger with binding.b [https://github.com/ruby/debug]
  gem "debug", platforms: %i[mri windows]
end

group :development do
  # Access an interactive console on exception pages or by calling 'console' anywhere in the code.
  gem "listen"
  gem "web-console"
  # Annotate Rails classes with schema and routes info
  gem "annotaterb", require: false
  # A Ruby static code analyzer and formatter
  gem "kamal"
  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :test do
  # Bundled gem on Ruby 4+; declared explicitly for the test suite
  gem "minitest"

  # Adds support for Capybara system testing and selenium driver
  gem "capybara"
  gem "selenium-webdriver"

  # Code coverage analysis; enabled with COVERAGE=1 bin/rails test
  gem "simplecov", require: false
end

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[windows jruby]

gem "dockerfile-rails", group: :development

gem "solid_cable"

gem "pundit"

gem "ruby-vips"

# PostHog analytics
gem "posthog-rails"
