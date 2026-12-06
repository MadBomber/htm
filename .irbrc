# frozen_string_literal: true

# HTM Interactive Development Console
# Usage: bin/console   (or irb from the repository root)
# The database is the one HTM is configured for: HTM_ENV, HTM_DATABASE__URL
#
# The console commands themselves are in bin/console_helpers.rb.

require_relative 'lib/htm'
require 'debug_me'
require_relative 'bin/console_helpers'

database = begin
  HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.connected?
  "✓ Database connected: #{HTM::SequelConfig.db.opts[:database] || 'unknown'}"
rescue => e
  "✗ Database connection failed: #{e.message}"
end

# After connecting: the model shortcuts (Node, Tag, ...) need the models loaded.
# extend makes the commands win over methods of the same name from ~/.irbrc,
# which IRB also loads; include gives the top level the constants. In that
# order: extending after including does nothing.
extend ConsoleHelpers # rubocop:disable Style/MixinUsage
include ConsoleHelpers # rubocop:disable Style/MixinUsage

# Sensible defaults for interactive use
HTM.configure do |config|
  config.job.backend = :inline
  config.embedding.provider = :lms
  config.embedding.model = 'text-embedding-nomic-embed-text-v1.5'
  config.embedding.dimensions = 768
  config.tag.provider = :lms
  config.tag.model = 'openai/gpt-oss-20b'
end

puts <<~BANNER
  #{'=' * 60}
  HTM Interactive Console
  #{'=' * 60}
  #{database}
  ✓ HTM configured (inline jobs, LM Studio provider at #{HTM.config.lms_url})
  ✓ Helpers loaded
  #{'=' * 60}

  Type 'htm_help' for available commands

BANNER

db_stats if HTM::SequelConfig.connected?
