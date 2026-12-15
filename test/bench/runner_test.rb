# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The runner's pieces and tier 2's answering, with fake models
class BenchRunnerTest < Minitest::Test
  B = HTM::Bench

  def test_only_bench_and_test_databases_may_be_emptied
    assert B::Database.benchable?('htm_bench')
    assert B::Database.benchable?('htmt139_test')
    refute B::Database.benchable?('htm_development')
    assert_equal %i[nodes tags], B::Database.tables_to_clear(%i[schema_migrations nodes tags schema_info])
  end

  def test_a_proposition_counts_as_the_turn_it_came_from
    index = B::TurnIndex.build({ 1 => 's01-1', 2 => 's01-2' }, [[7, 1], [8, 99]])

    assert_equal({ 1 => 's01-1', 2 => 's01-2', 7 => 's01-1' }, index)
  end

  def test_an_unknown_source_is_refused
    error = assert_raises(ArgumentError) { B::Configurator.check_sources!(%w[vector graph], known: %w[vector fulltext]) }

    assert_includes error.message, 'graph'
  end

  def test_the_models_name_the_deterministic_stand_ins
    models = B::Configurator.models(B::Settings.build(entities: false))

    assert_equal B::LexicalEmbedding::NAME, models['embedding']
    assert_equal B::Configurator::STAND_INS['tags'], models['tags']
    assert_nil models['entities']
    assert_nil models['propositions']
  end

  def test_a_row_names_the_sources_that_found_evidence
    question = B::Question.new(id: 'q', kind: 'single_fact', subset: 'tune', text: '?', reference_date: Date.today,
                               time_phrase: nil, answer: 'a', evidence: %w[t1])
    results = [{ 'id' => 5, 'sources' => %w[vector], 'token_count' => 3, 'content' => 'x', 'occurred_at' => nil },
               { 'id' => 6, 'sources' => %w[fulltext tags], 'token_count' => 4, 'content' => 'y', 'occurred_at' => nil }]
    row = B::Runner.new(corpus: nil, settings: B::Settings.build).row(question, results, { 5 => 't2', 6 => 't1' })

    assert_equal %w[t2 t1], row[:ranked]
    assert_equal %w[fulltext tags], row[:found_by]
    assert_equal 7, row[:tokens]
  end

  def test_answering_gives_the_answer_model_only_the_memories
    prompts = []
    answering = B::Answering.new(answer: ->(prompt) { prompts << prompt and 'Tallinn' }, judge: ->(_prompt) { "CORRECT\n" })
    question = B::Question.new(id: 'q', kind: 'single_fact', subset: 'tune', text: 'Where from?',
                               reference_date: Date.new(2026, 3, 31), time_phrase: nil, answer: 'Tallinn', evidence: %w[t1])
    outcome = answering.call(question, [{ 'date' => '2026-01-12', 'content' => 'Priya: ships from Tallinn' }])

    assert_equal({ answer: 'Tallinn', verdict: 'CORRECT', correct: true }, outcome)
    assert_includes prompts.first, '1. [2026-01-12] Priya: ships from Tallinn'
    assert_includes prompts.first, 'Today is 2026-03-31.'
  end

  def test_verdicts
    assert B::Answering.correct?('correct.')
    refute B::Answering.correct?('INCORRECT')
    assert_nil B::Answering.correct?('maybe')
  end

  def test_the_judge_prompt_matches_its_recorded_checksum
    assert_equal B::Prompts.judge_sha256, B::Prompts.load[:judge_sha256]
  end

  def test_a_model_is_named_provider_slash_model
    assert_equal [:lms, 'google/gemma-3-4b'], B::Chat.parse('lms/google/gemma-3-4b')
    assert_raises(ArgumentError) { B::Chat.parse('gemma') }
  end
end
