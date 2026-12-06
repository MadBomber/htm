# frozen_string_literal: true

require_relative 'test_helper'

# HTM::EntityDisambiguator: reading the disambiguator's answer, and failing safe
class EntityDisambiguatorTest < Minitest::Test
  Candidate = Struct.new(:id, :name, :entity_type, :aliases, :description)

  ALICE = Candidate.new(41, 'Alice Chen', 'person', ['Dr. Chen'], 'CTO of Globex')
  ADAM  = Candidate.new(42, 'Adam Chen', 'person', [], nil)
  BOTH  = [ALICE, ADAM].freeze
  MENTION = { name: 'A. Chen', type: 'person', surface_text: 'A. Chen' }.freeze

  def setup
    configure_htm_with_mocks
    HTM::EntityDisambiguator.reset_circuit_breaker!
  end

  def teardown
    HTM::EntityDisambiguator.reset_circuit_breaker!
    reset_htm_configuration
  end

  # pick

  def test_pick_reads_an_id
    assert_equal ADAM, HTM::EntityDisambiguator.pick(42, BOTH)
    assert_nil HTM::EntityDisambiguator.pick(7, BOTH)
    assert_nil HTM::EntityDisambiguator.pick(nil, BOTH)
  end

  def test_pick_reads_text_that_is_just_an_id_or_a_name
    assert_equal ALICE, HTM::EntityDisambiguator.pick(" id 41.\n", BOTH)
    assert_equal ALICE, HTM::EntityDisambiguator.pick('[41]', BOTH)
    assert_equal ADAM, HTM::EntityDisambiguator.pick('adam chen', BOTH)
  end

  def test_pick_takes_anything_else_as_unsure
    assert_nil HTM::EntityDisambiguator.pick('NONE', BOTH)
    assert_nil HTM::EntityDisambiguator.pick('', BOTH)
    assert_nil HTM::EntityDisambiguator.pick('Either 41 or 42', BOTH)
    assert_nil HTM::EntityDisambiguator.pick('None of the 41 candidates fit', BOTH)
    assert_nil HTM::EntityDisambiguator.pick(4.2, BOTH)
  end

  def test_pick_reads_a_hash_naming_a_candidate
    assert_equal ALICE, HTM::EntityDisambiguator.pick({ 'id' => 41 }, BOTH)
    assert_equal ADAM, HTM::EntityDisambiguator.pick({ name: 'Adam Chen' }, BOTH)
    assert_equal ADAM, HTM::EntityDisambiguator.pick(HTM::EntityDisambiguator.describe(ADAM), BOTH)
    assert_nil HTM::EntityDisambiguator.pick({}, BOTH)
  end

  def test_describe_is_what_the_disambiguator_is_shown
    assert_equal({ id: 41, name: 'Alice Chen', type: 'person', aliases: ['Dr. Chen'], description: 'CTO of Globex' },
                 HTM::EntityDisambiguator.describe(ALICE))
  end

  # choose

  def test_choose_hands_the_mention_the_context_and_the_candidates_to_the_disambiguator
    seen = nil
    disambiguate_with { |*arguments| (seen = arguments) && 41 }

    chosen = HTM::EntityDisambiguator.choose(mention: MENTION, context: 'A. Chen runs Globex', candidates: BOTH)

    assert_equal ALICE, chosen
    assert_equal [MENTION, 'A. Chen runs Globex', BOTH.map { HTM::EntityDisambiguator.describe(it) }], seen
  end

  def test_choose_passes_an_empty_context_when_there_is_none
    seen = nil
    disambiguate_with { |_mention, context, _candidates| (seen = context) && nil }

    assert_nil HTM::EntityDisambiguator.choose(mention: MENTION, candidates: BOTH)
    assert_equal '', seen
  end

  def test_a_failing_disambiguator_counts_as_unsure
    disambiguate_with { raise 'connection refused' }

    chosen = silently { HTM::EntityDisambiguator.choose(mention: MENTION, candidates: BOTH) }

    assert_nil chosen
    assert_equal 1, HTM::EntityDisambiguator.circuit_breaker.failure_count
  end

  def test_an_open_circuit_counts_as_unsure_without_a_call
    calls = 0
    disambiguate_with { (calls += 1) && 41 }
    breaker = HTM::EntityDisambiguator.circuit_breaker

    chosen = breaker.stub(:call, ->(*) { raise HTM::CircuitBreakerOpenError, 'open' }) do
      silently { HTM::EntityDisambiguator.choose(mention: MENTION, candidates: BOTH) }
    end

    assert_nil chosen
    assert_equal 0, calls
  end

  def test_the_circuit_breaker_is_named_after_the_service
    assert_equal 'entity_disambiguator', HTM::EntityDisambiguator.circuit_breaker_name
  end

  private

  def disambiguate_with(&answer)
    HTM.configure { |config| config.entity_disambiguator = answer }
  end

  # Runs the block with HTM's log output discarded
  def silently
    HTM.configure { |config| config.logger = Logger.new(IO::NULL) }
    yield
  end
end
