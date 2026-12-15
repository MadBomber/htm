# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'

# The entity: config section, its readers, prompts and default extractor.
# Nothing here touches the database or an LLM.
class EntityConfigTest < Minitest::Test
  def teardown
    reset_htm_configuration
  end

  # defaults

  def test_extraction_is_off_by_default
    config = HTM::Config.new

    refute config.entity.enabled
    refute config.extract_entities
  end

  def test_default_types_leave_dates_and_amounts_out
    assert_equal %w[person organization location product event], HTM::Config.new.entity_types
  end

  def test_default_settings
    config = HTM::Config.new

    assert_equal [:exact, 20, 200], [config.entity_resolution, config.entity_context_limit, config.entity_max_name_length]
    assert_in_delta 0.5, config.entity_min_confidence
    assert_in_delta 0.8, config.entity_fuzzy_threshold
  end

  def test_rarity_weighting_is_on_by_default_and_can_be_turned_off
    config = HTM::Config.new

    assert_equal [true, true], [config.entity.rarity_weighting, config.entity_rarity_weighting]

    config = with_env('HTM_ENTITY__RARITY_WEIGHTING' => 'false') { HTM::Config.new }

    assert_equal [false, false], [config.entity.rarity_weighting, config.entity_rarity_weighting]
  end

  def test_provider_and_model_default_to_the_tag_settings
    config = HTM::Config.new
    config.tag.provider = :openai
    config.tag.model = 'tag-model'

    assert_equal [:openai, 'tag-model'], [config.entity_provider, config.entity_model]

    config.entity.provider = 'anthropic'
    config.entity.model = 'entity-model'

    assert_equal [:anthropic, 'entity-model'], [config.entity_provider, config.entity_model]
  end

  # types

  def test_custom_types_extend_the_types
    config = HTM::Config.new
    config.entity.custom_types = %i[project Service person]

    assert_equal %w[person organization location product event project service], config.entity_types
  end

  def test_type_list_reads_lists_and_comma_separated_strings
    assert_equal %w[project work_of_art], HTM::Config::Readers.type_list('Project, work of art,,project')
    assert_equal %w[project service], HTM::Config::Readers.type_list([:project, 'Service'])
    assert_empty HTM::Config::Readers.type_list(nil)
  end

  # environment variables

  def test_env_vars_configure_the_section
    config = with_env('HTM_ENTITY__ENABLED' => 'true', 'HTM_ENTITY__CUSTOM_TYPES' => 'project,service',
                      'HTM_ENTITY__RESOLUTION' => 'fuzzy', 'HTM_ENTITY__MIN_CONFIDENCE' => '0.75',
                      'HTM_ENTITY__CONTEXT_LIMIT' => '5') { HTM::Config.new }

    assert config.extract_entities
    assert_equal %w[project service], config.entity_types.last(2)
    assert_equal [:fuzzy, 5], [config.entity_resolution, config.entity_context_limit]
    assert_in_delta 0.75, config.entity_min_confidence
  end

  def test_types_env_var_replaces_the_default_types
    config = with_env('HTM_ENTITY__TYPES' => 'person,project') { HTM::Config.new }

    assert_equal %w[person project], config.entity_types
  end

  # validation

  def test_an_unknown_resolution_is_rejected
    error = assert_raises(StandardError) { with_env('HTM_ENTITY__RESOLUTION' => 'psychic') { HTM::Config.new } }

    assert_match(/entity.resolution must be one of: exact, fuzzy, auto/, error.message)
  end

  def test_an_unknown_provider_is_rejected
    error = assert_raises(StandardError) { with_env('HTM_ENTITY__PROVIDER' => 'nonesuch') { HTM::Config.new } }

    assert_match(/entity_provider must be one of/, error.message)
  end

  def test_the_extractor_must_be_callable
    assert_raises(HTM::ValidationError) { HTM.configure { |config| config.entity_extractor = 'not callable' } }
  end

  # prompts

  def test_the_prompt_lists_the_types_and_the_text
    config = HTM::Config.new
    config.entity.custom_types = 'project'

    prompt = config.build_entity_extraction_prompt('Alice Chen moved to Berlin.')

    assert_includes prompt, 'ENTITY TYPES (use only these): person, organization, location, product, event, project'
    assert_includes prompt, 'TEXT: Alice Chen moved to Berlin.'
    assert_includes prompt, 'No entities are known yet.'
  end

  def test_the_prompt_shows_the_known_entities_by_type
    context = HTM::Config.new.build_entity_context({ 'person' => ['Alice Chen', 'Bob Ruiz'], 'location' => [] })

    assert_includes context, "- person: Alice Chen; Bob Ruiz"
    refute_includes context, 'location'
  end

  def test_the_prompt_never_asks_for_offsets
    config = HTM::Config.new

    refute_match(/offset|"start"|"end"/, config.build_entity_extraction_prompt('text') + config.build_entity_system_prompt)
  end

  def test_the_tag_prompt_mentions_entities_only_when_enabled
    config = HTM::Config.new
    note = 'Do NOT create tags for named people, organizations or places'

    refute_includes config.build_tag_extraction_prompt('text', []), note

    config.entity.enabled = true

    assert_includes config.build_tag_extraction_prompt('text', []), note
    assert_includes config.build_tag_extraction_prompt('text', ['database:postgresql']), note
  end

  def test_with_entity_note_leaves_the_context_alone_without_a_note
    config = HTM::Config.new
    config.entity.enabled = true
    config.entity.tag_prompt_note = ' '

    assert_equal 'context', config.with_entity_note('context')
  end

  # default extractor

  def test_the_default_extractor_asks_the_entity_model_and_returns_its_text
    config = HTM::Config.new
    config.entity.model = 'entity-model'
    config.entity.timeout = 11
    asked = []
    chat = Object.new
    chat.define_singleton_method(:with_instructions) { |text| asked << text }
    chat.define_singleton_method(:ask) { |prompt| (asked << prompt) && '[{"text": "Globex"}]' }
    context = Object.new
    context.define_singleton_method(:chat) { |**options| (asked << options) && chat }

    reply = config.stub(:configure_ruby_llm, nil) do
      HTM::Config::Builder.stub(:ruby_llm_context, ->(timeout) { (asked << timeout) && context }) do
        config.build_default_entity_extractor.call('Globex signed.', { 'organization' => ['Globex'] })
      end
    end

    assert_equal '[{"text": "Globex"}]', reply
    assert_equal [11, { model: 'entity-model', provider: config.tag_provider }], asked.first(2)
    assert_includes asked.last, '- organization: Globex'
  end

  def test_the_disambiguator_must_be_callable
    assert_raises(HTM::ValidationError) { HTM.configure { |config| config.entity_disambiguator = 'not callable' } }
  end

  def test_candidate_line_shows_id_name_aliases_and_description
    builder = HTM::Config::Builder

    assert_equal '- id 4: Alice Chen (also: Dr. Chen, Ally) - CTO of Globex',
                 builder.candidate_line(id: 4, name: 'Alice Chen', aliases: ['Dr. Chen', 'Ally'], description: ' CTO of Globex ')
    assert_equal '- id 5: Adam Chen', builder.candidate_line(id: 5, name: 'Adam Chen', aliases: [], description: nil)
  end

  def test_the_disambiguation_prompt_names_the_mention_the_text_and_the_candidates
    config = HTM::Config.new
    prompt = config.build_entity_disambiguation_prompt(
      { name: 'Alice Chenn', type: 'person', surface_text: 'Dr. Chenn' }, "Dr. Chenn of Globexxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
      [{ id: 4, name: 'Alice Chen', aliases: [], description: nil }, { id: 5, name: 'Alice Cheng', aliases: [], description: nil }]
    )

    assert_includes prompt, 'mentions the person "Dr. Chenn" (full name: "Alice Chenn")'
    assert_includes prompt, "- id 4: Alice Chen\n- id 5: Alice Cheng"
    assert_includes prompt, 'TEXT: Dr. Chenn of Globex'
    assert_operator prompt.count('x'), :<=, HTM::Config::Builder::DISAMBIGUATION_CONTEXT_LENGTH
  end

  def test_the_default_disambiguator_asks_the_entity_model
    config = HTM::Config.new
    asked = nil
    reply = config.stub(:entity_reply, ->(system_prompt, prompt) { (asked = [system_prompt, prompt]) && '4' }) do
      config.build_default_entity_disambiguator.call({ name: 'A', type: 'person', surface_text: 'A' }, 'A spoke',
                                                     [{ id: 4, name: 'Alice' }])
    end

    assert_equal '4', reply
    assert_match(/Answer with ONLY the id/, asked.first)
    assert_includes asked.last, '- id 4: Alice'
  end

  def test_reset_to_defaults_restores_the_default_disambiguator
    config = HTM::Config.new
    config.entity_disambiguator = ->(*) {}

    config.reset_to_defaults

    assert_equal 3, config.entity_disambiguator.arity
  end

  def test_reset_to_defaults_restores_the_default_extractor
    config = HTM::Config.new
    config.entity_extractor = ->(_text, _existing) { [] }

    config.reset_to_defaults

    assert_equal 2, config.entity_extractor.arity.abs
  end

  # services

  def test_the_entity_service_is_a_guarded_service
    assert_equal HTM::EntityService, HTM::Observability.guarded_services[:entity_service]
  end

  def test_entity_latency_is_a_null_instrument_when_telemetry_is_off
    HTM.configuration.telemetry_enabled = false
    HTM::Telemetry.reset!

    assert_kind_of HTM::Telemetry::NullInstrument, HTM::Telemetry.entity_latency
  end

  private

  def with_env(vars)
    saved = vars.keys.to_h { [it, ENV.fetch(it, nil)] }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| value ? ENV[key] = value : ENV.delete(key) }
  end
end
