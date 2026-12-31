# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# What enrichment costs, by type of call (HTM::Bench::CallMeter)
class BenchCallMeterTest < Minitest::Test
  B = HTM::Bench

  def setup
    now = 0.0
    @meter = B::CallMeter.new(clock: -> { now += 0.5 })
  end

  def test_calls_are_counted_and_timed_while_measuring
    config = HTM::Config.new
    config.tag_extractor = tagger = ->(text, _existing) { [text] }

    value = @meter.measuring(config) { 2.times.map { config.tag_extractor.call("a#{it}", []) } }

    assert_equal [%w[a0], %w[a1]], value
    assert_equal [2, 1.0, 0], @meter.to_h.values_at('tag_calls', 'tag_seconds', 'entity_calls')
    assert_same tagger, config.tag_extractor, 'the extractor is put back'
  end

  def test_the_bundled_generator_keeps_its_prefixes_while_measured
    config = HTM::Config.new
    config.embedding.model = 'nomic-embed-text'
    config.embedding_generator = config.bundled_embedding_generator

    assert_equal(['search_document: ', 'nomic-embed-text'],
                 @meter.measuring(config) { [config.embedding_prefix(:document), HTM::EmbeddingProfile.current(config)['model']] })
    config.embedding_generator = ->(_text) { [1.0] }

    assert_empty(@meter.measuring(config) { config.embedding_prefix(:document) })
  end

  def test_a_failed_call_is_counted_and_the_extractors_are_put_back
    config = HTM::Config.new
    config.embedding_generator = generator = ->(_text) { raise 'offline' }

    assert_raises(RuntimeError) { @meter.measuring(config) { config.embedding_generator.call('a') } }
    assert_equal 1, @meter.to_h['embedding_calls']
    assert_same generator, config.embedding_generator
  end

  def test_a_metered_callable_can_do_what_the_one_inside_can
    single = @meter.metered('proposition', ->(text) { text })
    both = @meter.metered('tag', B::Deterministic::TagLexicon.new({ 'a:b' => %w[camp] }))

    refute_respond_to single, :batch
    refute HTM::PropositionService.takes_context?(single)
    assert HTM::PropositionService.takes_context?(@meter.metered('proposition', ->(text, _context) { text }))
    assert_equal [['a:b'], []], both.batch(['We camp.', 'Hi.'], [])
    assert_equal 1, @meter.to_h['tag_calls'], 'a batch is one call'
  end

  def test_the_cost_of_a_type_is_given_per_turn_and_per_call
    ingest = { 'turns' => 4, 'tag_calls' => 10, 'tag_seconds' => 5.0, 'entity_calls' => 0, 'entity_seconds' => 0.0 }

    assert_equal({ 'tag' => { 'calls' => 10, 'per turn' => 2.5, 's per call' => 0.5, 'seconds' => 5.0 } }, B::CallMeter.costs(ingest))
    assert_empty B::CallMeter.costs({ 'turns' => 4 }), 'a result from before the calls were counted'
  end
end
