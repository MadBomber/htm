# frozen_string_literal: true

require_relative 'test_helper'

# HTM::EntityService: parsing, validation and the mentions it returns.
# The extractor is stubbed; nothing here touches the database or an LLM.
class EntityServiceTest < Minitest::Test
  TEXT = 'Dr. Chen left Acme Corp for Globex in Berlin.'

  def setup
    configure_htm_with_mocks
    HTM::EntityService.reset_circuit_breaker!
  end

  def teardown
    HTM::EntityService.reset_circuit_breaker!
    reset_htm_configuration
  end

  # extract

  def test_extract_returns_validated_mentions_with_offsets
    stub_extractor([{ text: 'Dr. Chen', type: 'person', canonical_name: 'Alice Chen', confidence: 0.9 }])

    mentions = HTM::EntityService.extract(TEXT)

    assert_equal [{ text: 'Dr. Chen', type: 'person', canonical_name: 'Alice Chen', confidence: 0.9,
                    start_offset: 0, end_offset: 8 }], mentions
  end

  def test_extract_passes_the_known_entities_to_the_extractor
    seen = nil
    HTM.configure { |config| config.entity_extractor = ->(_text, existing) { (seen = existing) && [] } }

    HTM::EntityService.extract(TEXT, existing_entities: { 'person' => ['Alice Chen'] })

    assert_equal({ 'person' => ['Alice Chen'] }, seen)
  end

  def test_htm_extract_entities_delegates_to_the_service
    stub_extractor('[{"text": "Berlin", "type": "location", "canonical_name": "Berlin"}]')

    mentions = HTM.extract_entities(TEXT)

    assert_equal([['Berlin', 'location', 38, 44]], mentions.map { it.values_at(:canonical_name, :type, :start_offset, :end_offset) })
  end

  def test_extract_wraps_extractor_failures
    HTM.configure do |config|
      config.entity_extractor = ->(_text, _existing) { raise 'connection refused' }
      config.logger = Logger.new(IO::NULL)
    end

    error = assert_raises(HTM::EntityError) { HTM::EntityService.extract(TEXT) }

    assert_match(/connection refused/, error.message)
  end

  def test_extract_raises_when_the_circuit_is_open
    HTM::EntityService.circuit_breaker.stub(:call, ->(*) { raise HTM::CircuitBreakerOpenError, 'open' }) do
      assert_raises(HTM::CircuitBreakerOpenError) { HTM::EntityService.extract(TEXT) }
    end
  end

  # parse_entities

  def test_parse_entities_reads_a_json_array
    parsed = HTM::EntityService.parse_entities('[{"text": "Globex", "type": "organization"}]')

    assert_equal [{ 'text' => 'Globex', 'type' => 'organization' }], parsed
  end

  def test_parse_entities_reads_json_in_a_code_fence
    reply = "```json\n[{\"text\": \"Globex\", \"type\": \"organization\"}]\n```"

    assert_equal(['Globex'], HTM::EntityService.parse_entities(reply).map { it['text'] })
  end

  def test_parse_entities_reads_json_surrounded_by_prose
    reply = "Here are the entities:\n[{\"text\": \"Globex\", \"type\": \"organization\"}]\nDone."

    assert_equal(['Globex'], HTM::EntityService.parse_entities(reply).map { it['text'] })
  end

  def test_parse_entities_reads_an_entities_object
    reply = '{"entities": [{"text": "Globex", "type": "organization"}]}'

    assert_equal(['Globex'], HTM::EntityService.parse_entities(reply).map { it['text'] })
    assert_equal(['Globex'], HTM::EntityService.parse_entities({ entities: [{ text: 'Globex' }] }).map { it['text'] })
  end

  def test_parse_entities_reads_one_mention_given_alone
    reply = '{"text": "Globex", "type": "organization", "canonical_name": "Globex"}'

    assert_equal(['Globex'], HTM::EntityService.parse_entities(reply).map { it['text'] })
    assert_equal(['Globex'], HTM::EntityService.parse_entities({ text: 'Globex', type: 'organization' }).map { it['text'] })
  end

  def test_parse_entities_reads_json_after_prose_with_a_bracket
    reply = "Entities [as requested] for {the text}:\n[{\"text\": \"Globex\", \"type\": \"organization\"}]\nDone [ok]."
    object = "Note [1]: {\"entities\": [{\"text\": \"Globex\", \"type\": \"organization\"}]}"

    assert_equal(['Globex'], HTM::EntityService.parse_entities(reply).map { it['text'] })
    assert_equal(['Globex'], HTM::EntityService.parse_entities(object).map { it['text'] })
  end

  def test_json_candidates_start_at_each_opening_bracket
    assert_equal ['[a]', '{"b": "]"}'], HTM::EntityService::Reply.candidates('x [a] {"b": "]"} y')
    assert_equal ['{"a": [1]}', '[1]'], HTM::EntityService::Reply.candidates('{"a": [1]} [')
    assert_equal ['no json'], HTM::EntityService::Reply.candidates('no json')
  end

  def test_parse_entities_drops_items_that_are_not_objects
    assert_equal [{ 'text' => 'Globex' }], HTM::EntityService.parse_entities(['Globex', { text: 'Globex' }, nil])
  end

  def test_parse_entities_treats_nothing_as_no_entities
    assert_empty HTM::EntityService.parse_entities(nil)
    assert_empty HTM::EntityService.parse_entities("  \n")
    assert_empty HTM::EntityService.parse_entities('{"note": "none"}')
  end

  def test_parse_entities_rejects_text_that_is_not_json
    assert_raises(HTM::EntityError) { HTM::EntityService.parse_entities('I found no entities.') }
    assert_raises(HTM::EntityError) { HTM::EntityService.parse_entities('[{"text": "Globex"') }
  end

  def test_parse_entities_rejects_other_responses
    assert_raises(HTM::EntityError) { HTM::EntityService.parse_entities(42) }
  end

  # normalization

  def test_normalize_falls_back_between_text_and_canonical_name
    only_text = HTM::EntityService.normalize({ 'text' => ' Globex ', 'type' => 'Organization' })
    only_name = HTM::EntityService.normalize({ 'name' => 'Globex', 'type' => 'organization', 'confidence' => '0.7' })

    assert_equal({ text: 'Globex', type: 'organization', canonical_name: 'Globex', confidence: nil }, only_text)
    assert_equal({ text: 'Globex', type: 'organization', canonical_name: 'Globex', confidence: 0.7 }, only_name)
  end

  def test_confidence_of_clamps_numbers_and_drops_the_rest
    assert_in_delta 1.0, HTM::EntityService.confidence_of(7)
    assert_in_delta 0.0, HTM::EntityService.confidence_of(-1)
    assert_nil HTM::EntityService.confidence_of('high')
    assert_nil HTM::EntityService.confidence_of(nil)
  end

  # validation

  def test_mention_problem_names_what_is_wrong
    valid = { text: 'Globex', type: 'organization', canonical_name: 'Globex', confidence: nil }

    assert_nil HTM::EntityService.mention_problem(valid)
    assert_match(/Unknown entity type/, HTM::EntityService.mention_problem(valid.merge(type: 'date')))
    assert_match(/below/, HTM::EntityService.mention_problem(valid.merge(confidence: 0.2)))
    assert_match(/Empty/, HTM::EntityService.mention_problem(valid.merge(canonical_name: '')))
  end

  def test_mention_problem_rejects_pronouns_and_generic_references
    valid = { text: 'Dr. Chen', type: 'person', canonical_name: 'Alice Chen', confidence: nil }

    assert_match(/"she" is not a name/, HTM::EntityService.mention_problem(valid.merge(text: 'she')))
    assert_match(/"The company" is not a name/, HTM::EntityService.mention_problem(valid.merge(canonical_name: 'The company')))
  end

  def test_reference_problem_names_the_generic_text
    assert_nil HTM::EntityService.reference_problem('Alice Chen', 'Dr. Chen')
    assert_equal 'Pronoun or generic reference "they" is not a name', HTM::EntityService.reference_problem('Globex', 'they')
  end

  def test_validate_and_filter_drops_pronoun_mentions_and_keeps_the_named_ones
    raw = [
      { 'text' => 'Dr. Chen', 'type' => 'person', 'canonical_name' => 'Alice Chen' },
      { 'text' => 'she', 'type' => 'person', 'canonical_name' => 'Alice Chen' },
      { 'text' => 'the company', 'type' => 'organization', 'canonical_name' => 'Acme Corp' },
      { 'text' => 'the team', 'type' => 'organization', 'canonical_name' => 'the team' }
    ]

    assert_equal(['Dr. Chen'], HTM::EntityService.validate_and_filter(raw).map { it[:text] })
  end

  def test_name_problem_checks_length_and_content
    assert_nil HTM::EntityService.name_problem('Globex')
    assert_match(/longer than 5/, HTM::EntityService.name_problem('Globex', max_length: 5))
    assert_match(/no letter or digit/, HTM::EntityService.name_problem('---'))
  end

  def test_validate_and_filter_drops_invalid_and_repeated_mentions
    raw = [
      { 'text' => 'Globex', 'type' => 'organization', 'canonical_name' => 'Globex' },
      { 'text' => 'GLOBEX', 'type' => 'organization', 'canonical_name' => 'globex' },
      { 'text' => 'last March', 'type' => 'date', 'canonical_name' => '2025-03' },
      { 'text' => 'Berlin', 'type' => 'location', 'canonical_name' => 'Berlin', 'confidence' => 0.1 },
      { 'text' => '', 'type' => 'person', 'canonical_name' => '' }
    ]

    kept = HTM::EntityService.validate_and_filter(raw, content: TEXT)

    assert_equal([%w[Globex organization]], kept.map { it.values_at(:text, :type) })
  end

  def test_validate_and_filter_drops_a_mention_the_content_does_not_have
    raw = [
      { 'text' => 'Globex', 'type' => 'organization', 'canonical_name' => 'Globex' },
      { 'text' => 'Initech', 'type' => 'organization', 'canonical_name' => 'Initech' },
      { 'text' => 'Chen', 'type' => 'person', 'canonical_name' => 'Alice Chen' },
      { 'text' => 'Glob', 'type' => 'organization', 'canonical_name' => 'Glob' }
    ]

    kept = HTM::EntityService.validate_and_filter(raw, content: TEXT)

    assert_equal(%w[Globex Chen], kept.map { it[:text] })
    assert_equal 4, HTM::EntityService.validate_and_filter(raw).size, 'nothing to check against without the content'
  end

  def test_extract_drops_a_mention_the_extractor_made_up
    stub_extractor([{ text: 'Initech', type: 'organization', canonical_name: 'Initech' },
                    { text: "Dr. Chen", type: 'person', canonical_name: 'Alice Chen' }])

    assert_equal(['Dr. Chen'], HTM::EntityService.extract(TEXT).map { it[:text] })
  end

  def test_validate_and_filter_keeps_each_surface_form_of_an_entity
    raw = [
      { 'text' => 'Dr. Chen', 'type' => 'person', 'canonical_name' => 'Alice Chen' },
      { 'text' => 'Alice', 'type' => 'person', 'canonical_name' => 'Alice Chen' }
    ]

    assert_equal(['Dr. Chen', 'Alice'], HTM::EntityService.validate_and_filter(raw).map { it[:text] })
  end

  def test_custom_types_are_accepted
    HTM.configure { |config| config.entity.custom_types = 'project, Service' }

    assert HTM::EntityService.known_type?(:project)
    assert HTM::EntityService.known_type?('service')
    refute HTM::EntityService.known_type?(:date)
  end

  private

  def stub_extractor(response)
    HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { response } }
  end
end
