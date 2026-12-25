# frozen_string_literal: true

require_relative '../test_helper'

# The domain: settings, and what the active profiles change in the entity
# types and prompts. Nothing here touches the database or an LLM.
class DomainConfigTest < Minitest::Test
  FIXTURES = File.expand_path('../fixtures/domains', __dir__)
  # The prompts HTM built before domain profiles existed (0.3.0)
  PROMPTS  = File.expand_path('../fixtures/prompts', __dir__)
  TEXT     = 'Alice Chen moved to Berlin.'

  def setup = @config = HTM::Config.new

  def teardown = reset_htm_configuration

  def test_the_default_prompts_are_what_they_were_before_profiles
    built = { 'entity_first' => @config.build_entity_extraction_prompt(TEXT),
              'entity_known' => @config.build_entity_extraction_prompt(TEXT, { 'person' => ['Alice Chen'] }),
              'tag_new' => @config.build_tag_extraction_prompt(TEXT, []),
              'tag_existing' => @config.build_tag_extraction_prompt(TEXT, ['database:postgresql']) }

    built.each { |name, prompt| assert_equal File.read("#{PROMPTS}/#{name}.txt"), prompt, name }
  end

  def test_the_entity_types_come_from_the_active_profiles
    activate('genetics')

    assert_equal %w[gene disease event], @config.entity_types
    @config.entity.custom_types = 'assay'

    assert_equal %w[gene disease event assay], @config.entity_types
  end

  def test_entity_types_set_by_hand_take_the_place_of_the_profiles_types
    activate('genetics')
    @config.entity.types = %w[person gene]

    assert_equal %w[person gene], @config.entity_types
    assert_includes @config.build_entity_type_list, "person, gene\n\nWhat these types mean:\n- gene: A gene"
    @config.entity.types = []

    assert_empty @config.entity_types
  end

  def test_the_prompt_explains_the_types_of_a_profile_that_describes_them
    activate('general,genetics')
    prompt = @config.build_entity_extraction_prompt(TEXT)

    assert_includes prompt, "product, event, gene, disease\n\nWhat these types mean:\n- gene: A gene or its protein product"
    refute_includes prompt, '- person:'
  end

  def test_an_extracted_mention_is_checked_against_the_active_profiles
    HTM.config.domain.profiles = ['genetics']
    HTM.config.domain.path = FIXTURES

    assert HTM::EntityService.known_type?('Gene')
    refute HTM::EntityService.known_type?('person')
  end

  def test_the_environment_names_the_profiles
    config = with_env('HTM_DOMAIN__PROFILES' => 'genetics,general', 'HTM_DOMAIN__PATH' => FIXTURES) { HTM::Config.new }

    assert_equal %w[genetics general], config.active_domain.profiles.map(&:name)
  end

  def test_an_unknown_profile_is_reported_when_the_configuration_loads_and_when_it_is_set
    assert_raises(HTM::DomainError) { with_env('HTM_DOMAIN__PROFILES' => 'nonesuch') { HTM::Config.new } }
    assert_raises(HTM::DomainError) { HTM.configure { |config| config.domain.profiles = ['nonesuch'] } }
  end

  private

  def activate(names)
    @config.domain.path = FIXTURES
    @config.domain.profiles = names
  end

  def with_env(vars)
    saved = vars.keys.to_h { [it, ENV.fetch(it, nil)] }
    ENV.update(vars)
    yield
  ensure
    ENV.update(saved)
  end
end
