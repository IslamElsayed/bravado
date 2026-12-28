# frozen_string_literal: true

source 'https://rubygems.org'

ruby file: '.ruby-version'

gem 'rails', '~> 8.1.4'

gem 'blueprinter', '~> 1.3'
gem 'bootsnap', require: false
gem 'pg', '~> 1.6'
gem 'puma', '>= 6.0'
gem 'tzinfo-data', platforms: %i[windows jruby]

group :development, :test do
  gem 'debug', platforms: %i[mri windows], require: 'debug/prelude'
  gem 'dotenv-rails'
  gem 'factory_bot_rails'
  gem 'rspec-rails', '~> 8.0'
  gem 'rubocop', require: false
end

group :test do
  gem 'shoulda-matchers', '~> 7.0'
  gem 'webmock'
end
