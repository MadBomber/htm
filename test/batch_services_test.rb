# frozen_string_literal: true

require_relative 'test_helper'

# Several texts with one model call: EmbeddingService.generate_batch,
# TagService.extract_batch and the default callables behind them
class BatchServicesTest < Minitest::Test
  # A callable that also takes several texts at once, and counts its calls
  class Batching
    attr_reader :calls

    def initialize(&reply)
      @reply = reply
      @calls = []
    end

    def call(text, *) = @calls << text
    def batch(texts, *) = (@calls << texts) && @reply.call(texts)
  end

  def setup
    reset_breakers
  end

  def teardown
    reset_htm_configuration
    reset_breakers
  end

  def test_a_batch_of_embeddings_is_one_request_in_order
    generator = embed_with { |texts| texts.map { [it.size.to_f, 1.0] } }

    results = HTM::EmbeddingService.generate_batch(%w[a bbb])

    assert_equal([[1.0, 1.0], [3.0, 1.0]], results.map { it[:embedding] })
    assert_equal HTM::SqlBuilder.sanitize_embedding([3.0, 1.0]), results.last[:storage_embedding]
    assert_equal [%w[a bbb]], generator.calls
  end

  def test_a_generator_for_one_text_is_called_for_each
    asked = []
    HTM.configuration.embedding_generator = ->(text) { (asked << text) && [1.0, 2.0] }

    refute_predicate HTM::EmbeddingService, :batches?
    assert_equal 2, HTM::EmbeddingService.generate_batch(%w[a b]).size
    assert_equal %w[a b], asked
  end

  def test_missing_or_invalid_vectors_fail_the_whole_batch
    { 'got 1' => [[1.0]], 'got 0' => nil, 'NaN' => [[1.0], [Float::NAN]], 'empty' => [[1.0], []] }.each do |message, vectors|
      embed_with { vectors }
      error = assert_raises(HTM::EmbeddingError) { HTM::EmbeddingService.generate_batch(%w[a b]) }

      assert_includes error.message, message
    end
  end

  def test_a_failed_batch_is_one_failure_for_the_circuit_breaker
    embed_with { raise 'offline' }
    assert_raises(HTM::EmbeddingError) { HTM::EmbeddingService.generate_batch(%w[a b c]) }

    assert_equal 1, HTM::EmbeddingService.circuit_breaker.failure_count
    4.times { assert_raises(HTM::EmbeddingError) { HTM::EmbeddingService.generate_batch(%w[a b c]) } }
    assert_raises(HTM::CircuitBreakerOpenError) { HTM::EmbeddingService.generate_batch(%w[a b c]) }
  end

  def test_a_batch_of_tags_is_validated_text_by_text
    HTM.configuration.tag_extractor = Batching.new { "[1] travel:camping, Not A Tag\n[2] NONE\n[3] database:users" }

    assert_equal [%w[travel:camping], [], %w[database:users]], HTM::TagService.extract_batch(['Camping.', 'Hi!', 'Many users.'])
  end

  def test_a_malformed_tag_reply_is_an_error_but_not_a_failed_call
    HTM.configuration.tag_extractor = Batching.new { "[1] travel:camping" }

    assert_raises(HTM::TagError) { HTM::TagService.extract_batch(%w[a b]) }
    assert_equal 0, HTM::TagService.circuit_breaker.failure_count, 'the provider answered'
  end

  def test_a_tag_extractor_for_one_text_is_called_for_each
    HTM.configuration.tag_extractor = ->(text, _existing) { ["about:#{text}"] }

    refute_predicate HTM::TagService, :batches?
    assert_equal [%w[about:a], %w[about:b]], HTM::TagService.extract_batch(%w[a b])
  end

  # The default callables, with RubyLLM replaced. The text looks like a placeholder on purpose.
  # rubocop:disable Style/FormatStringToken

  def test_the_default_generator_embeds_an_array_with_one_request
    config = HTM::Config.new
    asked = []
    client = Object.new
    client.define_singleton_method(:embed) { |input, **| (asked << input) && Struct.new(:vectors).new([[1.0], [2.0]]) }

    with_ruby_llm(client) { assert_equal [[1.0], [2.0]], config.build_default_embedding_generator.batch(%w[a b]) }
    assert_equal [%w[a b]], asked
  end

  def test_the_default_extractor_numbers_the_texts_in_one_prompt
    config = HTM::Config.new
    prompts = []
    client = Object.new
    client.define_singleton_method(:chat) { |**| self }
    client.define_singleton_method(:with_instructions) { |text| prompts << text }
    client.define_singleton_method(:ask) { |prompt| (prompts << prompt) && "[1] a:b\n[2] NONE" }

    with_ruby_llm(client) do
      assert_equal "[1] a:b\n[2] NONE", config.build_default_tag_extractor.batch(['First.', '100% of %{x}'], ['music:jazz'])
    end
    assert_includes prompts.first, 'several numbered texts'
    ["[1] First.\n[2] 100% of %{x}", 'EXACTLY 2 lines', 'paths: music:jazz'].each { assert_includes prompts.last, it }
  end

  # rubocop:enable Style/FormatStringToken

  private

  def embed_with(&) = HTM.configuration.embedding_generator = Batching.new(&)

  def with_ruby_llm(client, &)
    HTM::Config.load_ruby_llm!
    RubyLLM.stub(:context, ->(*) { client }, &)
  end

  def reset_breakers = [HTM::EmbeddingService, HTM::TagService].each(&:reset_circuit_breaker!)
end
