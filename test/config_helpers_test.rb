# frozen_string_literal: true

require_relative 'test_helper'

# Helpers behind HTM::Config: Coercion, RubyLlmSettings, Validator and Builder
class ConfigHelpersTest < Minitest::Test
  Coercion = HTM::Config::Coercion
  Builder = HTM::Config::Builder
  Validator = HTM::Config::Validator

  def test_typed_setting_converts_strings_to_the_defaults_type
    integer = Coercion::TypedSetting.new(path: [:proposition], key: :min_words, default: 5)
    float = Coercion::TypedSetting.new(path: %i[robots consolidator], key: :max_distance, default: 0.15)
    boolean = Coercion::TypedSetting.new(path: [:proposition], key: :enabled, default: true)

    assert_equal 3, integer.convert(" 3 ")
    assert_in_delta 0.2, float.convert("0.2")
    assert_equal false, boolean.convert("Off")
    assert_nil integer.convert(nil)
    assert_raises(ArgumentError) { integer.convert("three") }
    assert_equal "HTM_ROBOTS__CONSOLIDATOR__MAX_DISTANCE", float.env_var
  end

  def test_typed_settings_lists_nested_typed_defaults_only
    settings = Coercion.typed_settings({ "log_level" => 1, "chunking" => { "chunk_size" => 1024, "name" => "x" },
                                         "robots" => { "archivist" => { "min_group" => 3 } } })

    assert_equal([[[:chunking], :chunk_size], [%i[robots archivist], :min_group]], settings.map { [it.path, it.key] })
  end

  def test_numeric_env_vars_arrive_as_numbers
    with_env("HTM_PROPOSITION__MIN_WORDS" => "3", "HTM_CHUNKING__CHUNK_SIZE" => "512",
             "HTM_ROBOTS__CONSOLIDATOR__MAX_DISTANCE" => "0.2") do
      config = HTM::Config.new

      assert_equal 3, config.proposition.min_words
      assert_equal 512, config.chunking.chunk_size
      assert_in_delta 0.2, config.robots.consolidator.max_distance
    end
  end

  def test_a_non_numeric_env_var_names_itself
    with_env("HTM_CHUNKING__CHUNK_SIZE" => "big") do
      error = assert_raises(HTM::ConfigurationError) { HTM::Config.new }
      assert_match(/HTM_CHUNKING__CHUNK_SIZE must be an Integer like 1024/, error.message)
    end
  end

  def test_convert_in_place_leaves_absent_keys_absent
    section = MywayConfig::ConfigSection.new(port: '5432')
    port = Coercion::TypedSetting.new(path: [:database], key: :port, default: 5432)
    timeout = Coercion::TypedSetting.new(path: [:database], key: :timeout, default: 5000)
    Coercion.convert_in_place(section, :port, port.method(:convert))
    Coercion.convert_in_place(section, :timeout, timeout.method(:convert))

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

  private

  # Runs the block with +vars+ set in ENV, restoring the previous values
  def with_env(vars)
    saved = vars.keys.to_h { [it, ENV.fetch(it, nil)] }
    vars.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| value ? ENV[name] = value : ENV.delete(name) }
  end
end
