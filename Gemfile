# frozen_string_literal: true

source "https://rubygems.org"

# Specify your gem's dependencies in htm.gemspec
gemspec

gem "debug_me", "~> 1.0"
gem "minitest", "~> 5.0"

# Task runner (the test suite loads the .loki task files)
group :development, :test do
  gem "asgard", ">= 0.6.0"
  # The htm command and HTM::Admin, which the .loki tasks use (test_dbs,
  # examples setup, doc yard). It depends on this gem in turn; Gemfile.local
  # takes it from the sibling checkout.
  gem "htm-cli", "~> 0.4.0"
end

# Development tools
group :development do
  gem "activerecord" # only for pgdd's schema inspection (asgard doc db)
  gem "aigcm"
  gem "archspec", ">= 1.2.1" # quality gate: the architecture in Archspec.rb; 1.1 reports false violations
  gem "bundler-audit" # quality gate: known vulnerabilities in the bundle
  gem "exhale"        # quality gate: code that repeats what is already there
  gem "flog"
  gem "herb", ">= 0.11.3", require: false # through archspec and exhale; older ones have GHSA-6jg4-2m63-p9xr
  gem "irb"          # bin/console (a bundled gem, not a default one, as of Ruby 4.0)
  gem "pgdd"         # as-built database docs in docs/database/
  gem "pry"
  gem "pry-byebug"
  gem "rdoc", ">= 8.2.0", require: false # through irb and yard; older ones have GHSA-f2h7-gh53-jh39
  gem "rubocop"
  gem "yard"
  gem "yard-markdown"
end

# Testing tools
group :test do
  gem "activejob", require: false # exercises the :active_job job backend
  gem "parallel_tests", require: false
  gem "simplecov", ">= 1.3.3", require: false # older ones have GHSA-22cm-mw22-5p4v
  gem "webmock"
end
