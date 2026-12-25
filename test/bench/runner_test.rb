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

  def test_what_ingest_stored_includes_the_most_common_tags_nodes
    skip_without_database
    HTM.db.transaction(rollback: :always) do
      HTM.db[:node_tags].delete
      ids = Array.new(3) { HTM::Models::Node.create(content: "bench spread #{it} #{object_id}", token_count: 3).id }

      assert_equal 0, B::Database.stored['most_common_tag_nodes']
      ids.each { |node_id| HTM::Models::NodeTag.link_names(node_id:, names: ['bench:common', "bench:only-#{node_id}"]) }

      assert_equal [3, 6], B::Database.stored.values_at('most_common_tag_nodes', 'node_tags')
    end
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

  def test_the_enrichment_model_sets_tags_propositions_and_entities
    config = HTM::Config.new
    B::Configurator.enrichment_model(config, 'claude_code/claude-haiku-5-5')

    [config.tag, config.proposition, config.entity].each do |section|
      assert_equal ['claude_code', 'claude-haiku-5-5'], [section.provider.to_s, section.model]
    end
    assert_raises(ArgumentError) { B::Configurator.enrichment_model(config, 'haiku') }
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

  def test_recall_is_given_the_questions_moment_and_phrase
    given = nil
    htm = Object.new.tap { |fake| fake.define_singleton_method(:recall) { |_text, **options| (given = options) && [] } }
    question = B::Question.new(id: 'q', kind: 'temporal', subset: 'tune', text: '?', reference_date: Date.new(2026, 2, 12),
                               time_phrase: 'yesterday', answer: 'a', evidence: %w[t1])
    B::Runner.new(corpus: nil, settings: B::Settings.build).ask(htm, question, {})

    assert_equal ['yesterday', Time.utc(2026, 2, 12, 23, 59, 59)], given.values_at(:timeframe, :now)
  end

  def test_questions_are_asked_with_plain_index_scans_off
    skip_without_database
    setting = -> { HTM.db.get(Sequel.lit("current_setting('enable_indexscan')")) }

    assert_equal 'off', B::Database.exact_neighbours(&setting)
    assert_equal 'on', setting.call
  end

  def test_each_stored_turn_is_logged_with_its_time
    events = []
    times = [10.0, 12.5]
    htm = Object.new.tap { |fake| fake.define_singleton_method(:remember) { |*_args, **_options| 7 } }
    runner = B::Runner.new(corpus: nil, settings: B::Settings.build, log: ->(event) { events << event }, clock: -> { times.shift })

    assert_equal 7, runner.stored(htm, turn('D1:1', 's1', 'Gina: Hi Jon.'))
    assert_equal [{ event: 'turn', id: 'D1:1', seconds: 2.5 }], events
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
    assert B::Answering.correct?('**CORRECT**')
    refute B::Answering.correct?("\n**INCORRECT**")
  end

  def test_the_proposition_extractor_is_given_the_earlier_turns_of_the_session
    seen = []
    preceding = B::PrecedingTurns.new(limit: 1000)
    extractor = preceding.wrap(->(text, context = {}) { seen << [text, context] })
    turns = [turn('a1', 's1', 'Gina: Hi Jon.'), turn('a2', 's1', 'Jon: Lost my job yesterday.'), turn('b1', 's2', 'Gina: Any news?')]

    turns.each do |turn|
      preceding.at(turn)
      extractor.call(turn.content, { speaker: 'x' })
    end

    assert_equal(['', 'Gina: Hi Jon.', ''], seen.map { it.last[:preceding_context] })
    assert_equal 'x', seen.last.last[:speaker]
  end

  def test_preceding_turns_keep_the_end_and_never_replace_a_context_htm_found
    preceding = B::PrecedingTurns.new(limit: 12)
    preceding.at(turn('a1', 's1', 'Gina: one two three four'))
    preceding.at(turn('a2', 's1', 'Jon: five'))
    given = preceding.wrap(->(_text, context = {}) { context }).call('t', { preceding_context: 'the previous chunk' })

    assert_equal '...three four', preceding.text
    assert_equal 'the previous chunk', given[:preceding_context]
  end

  def test_a_wrapped_extractor_is_not_wrapped_twice
    inner = ->(_text, _context = {}) {}
    wrapped = B::PrecedingTurns.new.wrap(inner)

    assert_same inner, B::PrecedingTurns.unwrap(wrapped)
    assert_same inner, B::PrecedingTurns.unwrap(inner)
  end

  def test_pooled_runs_sum_their_counts_and_times
    runs = [{ rows: [1], models: { 'a' => 1 }, ingest: { 'nodes' => 2, 'seconds' => 1.25 }, questions: { 'seconds' => 1.0 } },
            { rows: [2], models: { 'a' => 1 }, ingest: { 'nodes' => 3, 'seconds' => 2.5, 'tags' => 4 } }]

    assert_equal({ rows: [1, 2], models: { 'a' => 1 }, ingest: { 'nodes' => 5, 'seconds' => 3.75, 'tags' => 4 },
                   questions: { 'seconds' => 1.0 } }, B::Runner.pool(runs))
  end

  def test_the_judge_prompt_matches_its_recorded_checksum
    assert_equal B::Prompts.judge_sha256, B::Prompts.load[:judge_sha256]
  end

  def test_a_model_is_named_provider_slash_model
    assert_equal [:lms, 'google/gemma-3-4b'], B::Chat.parse('lms/google/gemma-3-4b')
    assert_raises(ArgumentError) { B::Chat.parse('gemma') }
  end

  private

  def turn(id, session, text)
    speaker, said = text.split(': ', 2)
    B::Turn.new(id:, session_id: session, speaker:, time: Time.utc(2023, 1, 20), text: said)
  end
end
