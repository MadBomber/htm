# frozen_string_literal: true

require_relative '../test_helper'

# The bundled biomedical and pubtator profiles
class BiomedicalProfileTest < Minitest::Test
  def setup
    configure_htm_with_mocks
    HTM.config.domain.profiles = %w[biomedical]
  end

  def teardown = reset_htm_configuration

  def test_predicates_hold_between_the_types_of_the_profile
    assert HTM::Domain.allows?(:gene, :gene_associated_with_condition, :disease)
    assert HTM::Domain.allows?(:chemical, :treats, :disease)
    refute HTM::Domain.allows?(:disease, :treats, :chemical)
    assert_equal 10, HTM::Domain.predicates.size
  end

  def test_the_entity_prompt_names_and_explains_the_nine_types
    types = HTM::Domain.entity_types

    assert_equal 9, types.size
    assert_equal types, HTM.config.active_domain.described_types
    assert_equal types.map(&:name), HTM.config.entity_types
  end

  def test_only_the_pubtator_profile_sends_anything_to_the_outside
    HTM::Domain::Library.new.profiles.each { assert_equal it.name == 'pubtator', !it.annotator.nil?, it.name }
    HTM.config.domain.profiles = %w[biomedical pubtator]

    assert_equal ['pubtator'], HTM.config.active_domain.annotators.map(&:name)
    assert_equal 9, HTM::Domain.entity_types.size
  end

  def test_an_authority_is_asked_about_the_types_of_the_profile_only
    HTM.config.domain.profiles = %w[biomedical general]

    assert_equal %w[hgnc mesh go], HTM.config.active_domain.authority_sources('gene').map(&:name)
    assert_empty HTM.config.active_domain.authority_sources('person')
  end
end
