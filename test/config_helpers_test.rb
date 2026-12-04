# frozen_string_literal: true

require_relative 'test_helper'

# Helpers behind HTM::Config: Coercion, RubyLlmSettings, Validator and Builder
class ConfigHelpersTest < Minitest::Test
  Coercion = HTM::Config::Coercion
  Builder = HTM::Config::Builder
  Validator = HTM::Config::Validator

  def test_to_integer
    assert_equal 5432, Coercion.to_integer('5432')
    assert_nil Coercion.to_integer(nil)
    assert_equal 7, Coercion.to_integer(7)
  end

  def test_to_boolean
    assert_equal true, Coercion.to_boolean(' Yes ')
    assert_equal false, Coercion.to_boolean('off')
    assert_equal 'maybe', Coercion.to_boolean('maybe')
    assert_equal true, Coercion.to_boolean(true)
  end

  def test_convert_in_place_leaves_absent_keys_absent
    section = MywayConfig::ConfigSection.new(port: '5432')
    to_integer = Coercion.method(:to_integer)
    Coercion.convert_in_place(section, :port, to_integer)
    Coercion.convert_in_place(section, :timeout, to_integer)

    assert_equal({ port: 5432 }, section.to_h)
  end

  def test_wrap_provider_hashes
    section = MywayConfig::ConfigSection.new({})
    section[:openai] = { api_key: 'k' }
    Coercion.wrap_provider_hashes(section)

    assert_equal 'k', section[:openai].api_key
  end

  def test_ruby_llm_settings_values_skip_unset_options
    config = HTM::Config.new
    config.providers.lms = MywayConfig::ConfigSection.new(url: 'http://example.invalid:1234')

    values = HTM::Config::RubyLlmSettings.values(config, :lms)

    assert_equal({ lms_api_base: 'http://example.invalid:1234/v1' }, values)
    assert_empty HTM::Config::RubyLlmSettings.values(config, :unknown)
    assert_empty HTM::Config::RubyLlmSettings.values(config, nil)
  end

  def test_choice_error
    assert_nil Validator.choice_error(:week_start, :monday, %i[sunday monday])
    assert_equal 'week_start must be one of: sunday, monday (got :friday)',
                 Validator.choice_error(:week_start, :friday, %i[sunday monday])
  end

  def test_implements
    assert Validator.implements?(-> {}, :call)
    assert Validator.implements?(Logger.new(IO::NULL), :info, :warn, :error)
    refute Validator.implements?('text', :call)
  end

  def test_first_vector
    assert_equal [1.0, 2.0], Builder.first_vector([[1.0, 2.0], [3.0, 4.0]])
    assert_equal [1.0, 2.0], Builder.first_vector([1.0, 2.0])
    assert_equal 'x', Builder.first_vector('x')
  end

  def test_extract_embedding_from_each_response_shape
    vectors = Struct.new(:vectors)
    # Not a Struct: a Struct answers to_a, which is tried before embedding
    embedding = Class.new do
      def initialize(values) = @values = values
      def embedding = @values
    end

    assert_nil Builder.extract_embedding(nil)
    assert_equal [1.0], Builder.extract_embedding([1.0])
    assert_equal [1.0], Builder.extract_embedding(vectors.new([[1.0]]))
    assert_equal [2.0], Builder.extract_embedding(embedding.new([2.0]))
    assert_raises(HTM::EmbeddingError) { Builder.extract_embedding(Object.new) }
  end

  def test_extract_text
    assert_equal '', Builder.extract_text(nil)
    assert_equal 'hi', Builder.extract_text('hi')
    assert_equal 'body', Builder.extract_text(Struct.new(:content).new('body'))
    assert_equal '42', Builder.extract_text(42)
  end

  def test_parse_propositions
    assert_equal ['One fact.', 'Two facts.'], Builder.parse_propositions("- One fact.\n\n* Two facts.\n")
  end
end
