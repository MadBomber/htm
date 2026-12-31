# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The corpus, the adapter registry, the settings and the command line
class BenchCorpusTest < Minitest::Test
  B = HTM::Bench

  def test_problems_are_named
    turn = B::Turn.new(id: 't1', session_id: 's1', speaker: 'A', time: Time.utc(2026, 1, 5), text: 'same')
    question = B::Question.new(id: 'q1', kind: 'abstention', subset: 'c1', text: '?', reference_date: Date.new(2026, 2, 1),
                               time_phrase: nil, answer: 'no', evidence: ['t9'])
    error = assert_raises(ArgumentError) { corpus('tiny', turns: [turn, turn], questions: [question]).validate! }

    assert_includes error.message, 'duplicate turn id: t1'
    assert_includes error.message, 'q1: evidence names unknown turns t9'
    assert_includes error.message, 'q1: an abstention question has no evidence'
  end

  def test_corpora_run_together_are_stamped_with_their_sums
    stamp = B::Corpus.stamp([corpus('c1', left_out: 2), corpus('c2', left_out: 1)])

    assert_equal %w[c1 c2], stamp['subsets']
    assert_equal [2, 2, 3, 'f'], stamp.values_at('turns', 'questions', 'left_out', 'sha256')
    assert_equal({ 'single_fact' => 2 }, stamp['kinds'])
    assert_equal corpus('c1').stamp, B::Corpus.stamp([corpus('c1')])
  end

  def test_a_question_is_asked_at_the_end_of_its_reference_date
    question = B::Question.new(id: 'q1', kind: 'temporal', subset: 'c1', text: 'What happened last week?',
                               reference_date: Date.new(2026, 2, 12), time_phrase: 'last week', answer: 'a', evidence: %w[t1])

    assert_equal Time.utc(2026, 2, 12, 23, 59, 59), question.asked_at
    assert_equal(['last week', :auto, nil], B::TIMEFRAMES.map { question.timeframe(it) })
    assert_raises(KeyError) { question.timeframe('fortnight') }
  end

  def test_an_adapter_needs_load
    assert_raises(ArgumentError) { B::Adapters.register(:broken, Object.new) }
    assert_raises(ArgumentError) { B::Adapters.fetch(:nothing_here) }
  end

  def test_settings_are_validated_and_flattened
    settings = B::Settings.build(disabled_sources: %w[vector])

    refute settings.to_h['source.vector']
    assert settings.to_h['source.fulltext']
    assert_predicate settings, :deterministic?
    assert_raises(ArgumentError) { B::Settings.build(answer_model: 'lms/x') }
    assert_raises(ArgumentError) { B::Settings.build(limit: 0) }
  end

  def test_how_propositions_are_tagged_is_a_setting
    options = B::CommandLine.parse(%w[--propositions on --proposition-tags inherit])

    assert_equal 'inherit', options.settings.to_h['proposition_tags']
    assert_equal 'each', B::Settings.build.proposition_tags
    assert_raises(ArgumentError) { B::Settings.build(proposition_tags: 'some') }
  end

  def test_the_command_line_builds_the_settings
    options = B::CommandLine.parse(%w[--without-source vector,tags --without-source vector --propositions on --label x --check])

    assert_equal %w[vector tags], options.settings.disabled_sources
    assert options.settings.propositions
    assert options.check
    assert_equal 'x', options.label
    assert_raises(OptionParser::InvalidArgument) { B::CommandLine.parse(%w[--embedding semantic]) }
  end

  def test_the_enrichment_model_has_a_default_and_can_be_named
    assert_equal B::DEFAULT_ENRICHMENT_MODEL, B::CommandLine.parse([]).settings.enrichment_model
    assert_equal 'lms/x', B::CommandLine.parse(%w[--enrichment-model lms/x]).settings.enrichment_model
  end

  def test_tier2_uses_the_default_models_unless_one_is_named
    defaults = B::CommandLine.parse(%w[--tier2]).settings

    assert_equal [B::DEFAULT_ANSWER_MODEL, B::DEFAULT_JUDGE_MODEL], [defaults.answer_model, defaults.judge_model]
    assert_predicate defaults, :tier2?
    %w[--tier2 --judge-model lms/x --judge-model lms/x --tier2].each_slice(3) do |args|
      settings = B::CommandLine.parse(args).settings

      assert_equal [B::DEFAULT_ANSWER_MODEL, 'lms/x'], [settings.answer_model, settings.judge_model]
    end
  end

  def test_locomo_is_the_default_and_conversations_can_be_named
    assert_equal B::Dataset.path, B::CommandLine.parse([]).source
    assert_equal 'locomo', B::CommandLine.parse([]).adapter
    assert_equal 'x.json#conv-26,conv-30', B::CommandLine.parse(%w[--corpus x.json --conversations conv-26,conv-30]).source
  end

  private

  def corpus(subset, turns: nil, questions: nil, left_out: 0)
    turns ||= [B::Turn.new(id: "#{subset}-t1", session_id: 's1', speaker: 'A', time: Time.utc(2026, 1, 5), text: subset)]
    questions ||= [B::Question.new(id: "#{subset}-q1", kind: 'single_fact', subset:, text: '?', reference_date: Date.new(2026, 2, 1),
                                   time_phrase: nil, answer: subset, evidence: [turns.first.id])]
    B::Corpus.new(name: subset, version: '1', description: 'tiny', sessions: [B::Session.new(id: 's1', turns:)], questions:,
                  taxonomy: {}, entities: [], fingerprint: 'f', left_out:)
  end
end
