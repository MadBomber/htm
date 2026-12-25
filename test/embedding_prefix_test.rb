# frozen_string_literal: true

require_relative 'test_helper'

# The task prefix put before embedded text (HTM::Config::EmbeddingPrefixes)
# and the role each caller embeds under
class EmbeddingPrefixTest < Minitest::Test
  NOMIC = 'text-embedding-nomic-embed-text-v1.5'

  # Hears the text the generator is given, and stands in for HTM's own
  class Recorder
    attr_reader :texts

    def initialize = @texts = []

    def call(text)
      @texts << text
      [0.1, 0.2, 0.3]
    end
  end

  # An embedding service that knows nothing of roles
  module PlainService
    def self.embed(text) = [text]
  end

  def setup
    reset_htm_configuration
    @config = HTM.config
    @config.embedding.model = NOMIC
    HTM::EmbeddingService.reset_circuit_breaker!
  end

  def teardown = reset_htm_configuration

  # Settings, and the document and query prefixes they give with HTM's own
  # generator and with a custom one
  CASES = {
    'nomic, nothing set' => [{ model: NOMIC }, ['search_document: ', 'search_query: '], ['', '']],
    'nomic by another name' => [{ model: 'nomic-ai/Nomic-Embed-Text-v2-moe' }, ['search_document: ', 'search_query: '], ['', '']],
    'another nomic model' => [{ model: 'nomic-embed-code' }, ['', ''], ['', '']],
    'another model' => [{ model: 'text-embedding-004' }, ['', ''], ['', '']],
    'no model' => [{ model: nil }, ['', ''], ['', '']],
    'prefixes set' => [{ model: 'e5-base', document_prefix: 'passage: ', query_prefix: 'query: ' },
                       ['passage: ', 'query: '], ['passage: ', 'query: ']],
    'prefixes turned off' => [{ model: NOMIC, document_prefix: '', query_prefix: '' }, ['', ''], ['', '']],
    'one prefix set' => [{ model: NOMIC, query_prefix: 'ask: ' }, ['search_document: ', 'ask: '], ['', 'ask: ']]
  }.freeze

  CASES.each do |name, (settings, bundled, custom)|
    define_method(:"test_#{name.tr(' ,', '_')}") do
      settings.each { |key, value| @config.embedding[key] = value }
      assert_equal custom, prefixes, 'with a custom generator'

      hear_bundled_generator
      assert_equal bundled, prefixes, "with HTM's own generator"
    end
  end

  def test_an_unknown_role_is_refused
    assert_raises(ArgumentError) { @config.embedding_prefix(:title) }
  end

  def test_text_is_embedded_as_a_document_unless_it_is_a_query
    heard = hear_bundled_generator

    assert_equal [0.1, 0.2, 0.3], HTM.embed('stored')
    assert_equal [0.1, 0.2, 0.3], HTM.embed_query('asked')
    assert_equal ['search_document: stored', 'search_query: asked'], heard.texts
  end

  def test_a_search_embeds_as_a_query_when_the_service_can
    heard = hear_bundled_generator

    HTM::EmbeddingProfile.stub(:warn_if_stale, false) { HTM::EmbeddingProfile.embed_query(HTM, 'asked') }

    assert_equal ['search_query: asked'], heard.texts
  end

  def test_a_search_uses_embed_of_a_service_without_roles
    assert_equal ['asked'], HTM::EmbeddingProfile.embed_query(PlainService, 'asked')
  end

  private

  def prefixes = %i[document query].map { @config.embedding_prefix(it) }

  # Puts a recorder where HTM's own generator is
  def hear_bundled_generator
    Recorder.new.tap do |recorder|
      @config.instance_variable_set(:@bundled_embedding_generator, recorder)
      @config.embedding_generator = recorder
    end
  end
end
