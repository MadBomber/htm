# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The corpus, the native adapter, the settings and the command line
class BenchCorpusTest < Minitest::Test
  B = HTM::Bench

  def test_larkspur_is_a_usable_corpus_with_every_kind_of_question
    corpus = B::Adapters.load(:native, B::CommandLine::DEFAULT_CORPUS)

    assert_empty corpus.problems
    assert_equal (B::KINDS - %w[open_domain]).sort, corpus.questions.map(&:kind).uniq.sort
    assert_equal %w[held_out tune], corpus.subsets.sort
  end

  def test_every_evidence_turn_is_inside_its_questions_timeframe
    corpus = B::Adapters.load(:native, B::CommandLine::DEFAULT_CORPUS)
    times = corpus.turns.to_h { [it.id, it.time] }
    outside = corpus.questions.flat_map do |question|
      timeframe = B::ReferenceTime.timeframe(question.reference_date, phrase: question.time_phrase)
      question.evidence.reject { timeframe.cover?(times.fetch(it)) }.map { "#{question.id}: #{it}" }
    end

    assert_empty outside
  end

  def test_turns_without_a_time_follow_each_other_from_nine
    corpus = native(turns: [{ 'id' => 't1', 'speaker' => 'A', 'text' => 'one' },
                            { 'id' => 't2', 'speaker' => 'B', 'text' => 'two' }])

    assert_equal [Time.utc(2026, 1, 5, 9), Time.utc(2026, 1, 5, 9, 1)], corpus.turns.map(&:time)
    assert_equal 'A: one', corpus.turns.first.content
  end

  def test_problems_are_named
    error = assert_raises(ArgumentError) do
      native(turns: [{ 'id' => 't1', 'speaker' => 'A', 'text' => 'same' }, { 'id' => 't1', 'speaker' => 'A', 'text' => 'same' }],
             questions: [{ 'id' => 'q1', 'kind' => 'abstention', 'question' => '?', 'reference_date' => '2026-02-01',
                           'answer' => 'no', 'evidence' => ['t9'] }])
    end

    assert_includes error.message, 'duplicate turn id: t1'
    assert_includes error.message, 'q1: evidence names unknown turns t9'
    assert_includes error.message, 'q1: an abstention question has no evidence'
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

  def test_the_command_line_builds_the_settings
    options = B::CommandLine.parse(%w[--without-source vector,tags --without-source vector --propositions on --label x --check])

    assert_equal %w[vector tags], options.settings.disabled_sources
    assert options.settings.propositions
    assert options.check
    assert_equal 'x', options.label
    assert_raises(OptionParser::InvalidArgument) { B::CommandLine.parse(%w[--embedding semantic]) }
  end

  private

  def native(turns:, questions: nil)
    questions ||= [{ 'id' => 'q1', 'kind' => 'single_fact', 'question' => '?', 'reference_date' => '2026-02-01',
                     'answer' => 'one', 'evidence' => [turns.first['id']] }]
    B::Adapters::Native.new.build({ 'name' => 'tiny', 'version' => 1,
                                    'sessions' => [{ 'id' => 's1', 'date' => '2026-01-05', 'turns' => turns }],
                                    'questions' => questions }, fingerprint: 'f')
  end
end
