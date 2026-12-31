# frozen_string_literal: true

require 'simplecov'
SimpleCov.start do
  add_filter '/test/'
  add_filter '/vendor/'

  add_group 'Core',         'lib/htm.rb'
  add_group 'Long-term',    'lib/htm/long_term_memory'
  add_group 'Models',       'lib/htm/models'
  add_group 'Jobs',         'lib/htm/jobs'
  add_group 'Loaders',      'lib/htm/loaders'
  add_group 'Config',       'lib/htm/config'

  enable_coverage :branch
end

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

# Ensure test environment is set BEFORE loading HTM
# This is critical because HTM::Config reads environment at load time
ENV['HTM_ENV'] = 'test'

# parallel_tests: worker N (TEST_ENV_NUMBER "2", "3", ...; the first is "")
# gets its own database, <service>N_test (htm2_test by default), through its
# own service name, so the {service}_{environment} naming rule still holds.
# test.loki's worker_env names the databases the same way when it creates them.
if (worker = ENV.fetch('TEST_ENV_NUMBER', '')) && !worker.empty?
  service = ENV.fetch('HTM_SERVICE__NAME', 'htm')
  ENV['HTM_SERVICE__NAME'] = "#{service}#{worker}"
  ENV['HTM_DATABASE__URL'] = ENV['HTM_DATABASE__URL']&.sub(%r{/#{Regexp.escape(service)}_test\b}, "/#{service}#{worker}_test")
end

# Safety check: Refuse to run tests against non-test databases
# Database name must end with _test (e.g., htm_test, myapp_test)
if ENV['HTM_DATABASE__URL'] && !ENV['HTM_DATABASE__URL'].include?('_test')
  service_name = ENV['HTM_SERVICE__NAME'] || 'htm'
  abort <<~ERROR
    SAFETY CHECK FAILED: Tests must run against a test database!

    HTM_DATABASE__URL is set to: #{ENV['HTM_DATABASE__URL']}

    This does not appear to be a test database (must contain '_test').
    Running tests against development or production databases can corrupt data.

    To fix, either:
      1. Run tests via: asgard test (recommended)
      2. Set: export HTM_DATABASE__URL="postgresql://#{ENV.fetch('USER', nil)}@localhost:5432/#{service_name}_test"
      3. Unset HTM_DATABASE__URL and let defaults.yml handle it

  ERROR
end

require "htm"

require "minitest/autorun"
require "tiktoken_ruby"

# Mock embedding service for tests that don't require a real LM Studio server
class MockEmbeddingService
  attr_reader :provider, :llm_client, :dimensions

  def initialize(provider = :lms, model: 'gpt-oss', lms_url: nil, dimensions: nil, cache_size: 1000)
    @provider = provider
    @model = model
    @lms_url = lms_url || ENV['LMS_API_BASE'] || 'http://localhost:1234/v1'
    # Default to 1536 for most common embedding models
    # Database now supports up to 3072 dimensions (will auto-pad)
    # Respect HTM_EMBEDDINGS_DIMENSION if set
    @dimensions = dimensions || ENV['HTM_EMBEDDINGS_DIMENSION']&.to_i || 1536
    # Mock client object
    @llm_client = Object.new
    @tokenizer = Tiktoken.encoding_for_model("gpt-3.5-turbo")

    # Initialize embedding cache (same as real EmbeddingService)
    return unless cache_size.positive?
    require 'lru_redux'
    require 'digest'
    @embedding_cache = LruRedux::Cache.new(cache_size)
    @cache_stats = { hits: 0, misses: 0 }
  end

  def embed(text)
    # Return uncached if cache disabled
    return embed_uncached(text) unless @embedding_cache

    # Generate cache key from text
    cache_key = Digest::SHA256.hexdigest(text)

    # Try to get from cache
    cached = @embedding_cache[cache_key]
    if cached
      @cache_stats[:hits] += 1
      return cached
    end

    # Cache miss - generate embedding
    @cache_stats[:misses] += 1
    embedding = embed_uncached(text)

    # Store in cache
    @embedding_cache[cache_key] = embedding
    embedding
  end

  def cache_stats
    return nil unless @embedding_cache

    total = @cache_stats[:hits] + @cache_stats[:misses]
    hit_rate = total.positive? ? (@cache_stats[:hits].to_f / total * 100).round(2) : 0.0

    {
      hits: @cache_stats[:hits],
      misses: @cache_stats[:misses],
      hit_rate: hit_rate,
      size: @embedding_cache.count
    }
  end

  def count_tokens(text)
    @tokenizer.encode(text.to_s).length
  rescue
    text.to_s.split.size
  end

  private

  def embed_uncached(text)
    # Return deterministic mock embeddings based on text hash
    seed = text.hash.abs
    @dimensions.times.map { |i| Random.new(seed + i).rand(-1.0..1.0) }
  end
end

# Helper to check if the LM Studio server is up
def lms_available?
  return @lms_available if defined?(@lms_available)

  begin
    require 'net/http'
    uri = URI.parse("#{HTM::Config.openai_api_base(ENV['LMS_API_BASE'] || 'http://localhost:1234')}/models")
    @lms_available = Net::HTTP.get_response(uri).is_a?(Net::HTTPSuccess)
  rescue StandardError
    @lms_available = false
  end

  @lms_available
end

# Configure HTM with mock services for testing
#
# @param dimensions [Integer] Embedding dimensions (default: 768)
# @return [MockEmbeddingService] The mock service instance
#
def configure_htm_with_mocks(dimensions: 768)
  mock_service = MockEmbeddingService.new(dimensions: dimensions)

  HTM.configure do |config|
    # Use inline backend for synchronous test execution
    config.job.backend = :inline

    # Mock embedding generator
    config.embedding_generator = lambda { |text|
      seed = text.hash.abs
      dimensions.times.map { |i| Random.new(seed + i).rand(-1.0..1.0) }
    }

    # Mock tag extractor (returns empty tags to speed up tests)
    config.tag_extractor = ->(_text, _ontology) { [] }

    # Mock proposition extractor (returns empty propositions to speed up tests)
    config.proposition_extractor = ->(_text) { [] }

    # Disable proposition extraction by default in tests
    config.proposition.enabled = false

    # Mock entity extractor (returns no entities to speed up tests)
    config.entity_extractor = ->(_text, _existing_entities) { [] }
    # Mock entity disambiguator (never sure, so no LLM is asked)
    config.entity_disambiguator = ->(_mention, _context, _candidates) {}

    # Disable entity extraction by default in tests
    config.entity.enabled = false

    # Mock token counter
    config.token_counter = lambda { |text|
      begin
        Tiktoken.encoding_for_model("gpt-3.5-turbo").encode(text.to_s).length
      rescue
        text.to_s.split.size
      end
    }

    # Set embedding dimensions
    config.embedding.dimensions = dimensions
  end

  mock_service
end

# The method as its class wrote it, with its parameters (see HTM::Namespace::Bound)
def defined_method(target, name) = HTM::Namespace::Bound.original(target, name)

# Runs the block with HTM::PropositionService.extract_attributed (what
# GeneratePropositionsJob calls) returning the given propositions, so no
# extractor is called
#
# @param texts [Array<String>] the propositions
# @param speaker [String, nil] who said each of them
# @return [Object] the block's value
#
def stub_extracted_propositions(texts, speaker: nil, &)
  propositions = texts.map { HTM::PropositionService::Proposition.new(text: it, speaker:) }
  HTM::PropositionService.stub(:extract_attributed, propositions, &)
end

# Reset HTM configuration to defaults (with mock services)
def reset_htm_configuration
  HTM.reset_configuration!
  configure_htm_with_mocks
end

# Check if database is available for integration tests
# Returns true if database is configured (via URL or individual settings) and we can connect
def database_available?
  return @database_available if defined?(@database_available)

  begin
    # Check if connection is already established and working
    if HTM::SequelConfig.connected?
      @database_available = true
      return true
    end

    # Check if database is configured via the config system
    # This works with HTM_DATABASE__URL env var OR individual settings
    # from defaults.yml (e.g., htm_test for test environment)
    unless HTM.config.database_configured?
      @database_available = false
      return false
    end

    # Establish connection using HTM's config
    HTM::SequelConfig.establish_connection!
    @database_available = HTM::SequelConfig.connected?
  rescue
    @database_available = false
  end

  @database_available
end

# Helper method for tests that require database
# Use in setup: `skip_without_database` (returns early if DB not available)
#
# With REQUIRE_TEST_DATABASE=true, as in CI, the test fails instead: a run that
# skipped every database test would otherwise pass.
def skip_without_database(env = ENV)
  return if database_available?

  message = "Database not configured or unavailable. Set HTM_DATABASE__URL or ensure defaults.yml database settings are correct."
  env['REQUIRE_TEST_DATABASE'] == 'true' ? flunk(message) : skip(message)
end

# For tests of hnsw.iterative_scan, which pgvector has since 0.8. HTM works
# without it, but a filtered vector search can then return too few rows.
def skip_without_iterative_scan
  skip_without_database
  known = HTM.db.synchronize { HTM::VectorSession.load_library(it) && HTM::VectorSession.known(it) }
  skip "This pgvector has no hnsw.iterative_scan (before 0.8)" unless known.include?('hnsw.iterative_scan')
end

# Include in tests of what is done with a node's nearest neighbors. It makes
# PostgreSQL compare every row instead of taking the HNSW index, which is
# approximate: rows that other tests deleted stay in it until a vacuum, and the
# tests' vectors, at right angles to all others, are easily missed.
# vector_session_test.rb tests searches that take the index.
module ExactNeighbors
  SETTINGS = { enable_indexscan: "off", enable_seqscan: "on", enable_sort: "on" }.freeze

  def run
    return super unless database_available?

    HTM.db.synchronize do |conn|
      SETTINGS.each { |name, value| conn.exec("SET #{name} = #{value}") }
      super
    ensure
      SETTINGS.each_key { conn.exec("RESET #{it}") }
    end
  end
end

# Setup default test configuration
configure_htm_with_mocks
