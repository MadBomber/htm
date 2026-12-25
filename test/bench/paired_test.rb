# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'
require 'json'
require 'stringio'
require 'tmpdir'

# Two runs compared question by question
class BenchPairedTest < Minitest::Test
  B = HTM::Bench
  KIND = 'single_fact'

  def test_a_turn_below_the_cutoff_fell_out
    move = moved(%w[t1], %w[t1 t2 t3], %w[t2 t3 t1]).fell_out.first

    assert_equal ['q1', KIND, 't1', 1, 3], move.to_h.values
  end

  def test_a_turn_above_the_cutoff_entered
    comparison = moved(%w[t1], %w[t2 t3], %w[t1 t2 t3])

    assert_empty comparison.fell_out
    assert_equal([[nil, 1]], comparison.entered.map { [it.before, it.after] })
  end

  def test_a_move_within_the_first_k_is_not_reported
    comparison = moved(%w[t1], %w[t1 t2], %w[t2 t1])

    assert_empty comparison.moves
    assert_empty comparison.worse
  end

  def test_a_turn_outside_the_first_k_of_both_runs_is_not_reported
    unfound = moved(%w[t9], %w[t1 t2], %w[t2 t1])
    below = moved(%w[t3], %w[t1 t2 t3], %w[t1 t2])

    assert_empty unfound.moves
    assert_empty below.moves
  end

  def test_each_evidence_turn_is_followed_on_its_own
    comparison = moved(%w[t1 t2], %w[t1 t2 t3], %w[t1 t3 t2])

    assert_equal %w[t2], comparison.fell_out.map(&:turn)
    assert_equal %w[q1], comparison.worse
  end

  def test_a_question_that_lost_one_turn_and_found_another_got_worse
    comparison = moved(%w[t1 t2], %w[t1 t3 t4], %w[t2 t3 t4])

    assert_equal %w[q1], comparison.worse
    assert_empty comparison.better
  end

  def test_questions_without_evidence_are_counted_but_not_compared
    comparison = moved([], %w[t1], %w[t2])

    assert_equal 1, comparison.skipped
    assert_empty comparison.kinds
  end

  # ---- runs that cannot be compared ----

  def test_other_questions_are_refused
    assert_refused(/questions asked in the first run only: 1 \(q1\); questions asked in the second run only: 1 \(q2\)/,
                   stored([row('q1', %w[t1], [])]), stored([row('q2', %w[t1], [])]))
  end

  def test_other_evidence_is_refused
    assert_refused(/questions with different evidence: 1 \(q1\)/, stored([row('q1', %w[t1], [])]), stored([row('q1', %w[t2], [])]))
  end

  def test_other_data_is_refused
    assert_refused(/the runs read different data/, stored([]), stored([], sha256: 'other'))
  end

  def test_a_log_that_lacks_questions_is_refused
    short = stored([row('q1', %w[t1], [])]).merge(rows: [])

    assert_refused(/r's log holds 0 of its 1 questions/, short, short)
  end

  def test_a_log_that_repeats_a_question_is_refused
    twice = stored([row('q1', %w[t1], []), row('q1', %w[t1], [])])

    assert_refused(/r's log asks 1 questions more than once/, twice, twice)
  end

  def test_a_cutoff_past_the_results_asked_for_is_refused
    assert_refused(/k must be from 1 to 3/, stored([]), stored([]), k: 4)
  end

  def test_only_the_first_few_questions_are_named
    problems = B::Paired.question_problems(%w[a b c d].to_h { [it, row(it, [], [])] }, {})

    assert_equal ['questions asked in the first run only: 4 (a, b, c, ...)'], problems
  end

  # ---- the text and the command ----

  def test_the_report_lists_the_turns_and_counts_the_kinds
    text = report([row('q1', %w[t1], %w[t1 t2 t3]), row('q2', %w[t1], [])], [row('q1', %w[t1], %w[t2 t3]), row('q2', %w[t1], %w[t1])])

    assert_match(/^q1\s+single_fact\s+t1\s+1\s+-$/, text)
    assert_match(/^q2\s+single_fact\s+t1\s+-\s+1$/, text)
    assert_match(/^all\s+2\s+1\s+1\s+0\s+1\s+1$/, text)
  end

  def test_the_report_names_what_differs_between_the_runs
    first = result([])
    second = first.merge('settings' => { 'limit' => 3, 'entities' => false }, 'git' => { 'commit' => 'def', 'dirty' => true },
                         'models' => { 'embedding' => 'other' })
    text = B::Paired::Text.report(first, second, compare([], []))

    assert_includes text, 'One setting differs:'
    assert_includes text, 'commit: abc -> def (uncommitted changes)'
    assert_includes text, 'embedding model: "lexical" -> "other"'
  end

  def test_the_gate_fails_only_when_a_question_got_worse
    in_store([row('q1', %w[t1], %w[t2 t3 t1])], [row('q1', %w[t1], %w[t1])]) do |options|
      assert_equal 0, diff(*options, '--fail-on-worse', 'a', 'b')
      assert_equal 1, diff(*options, '--fail-on-worse', 'b', 'a')
      assert_equal 0, diff(*options, 'b', 'a')
    end
  end

  def test_the_command_takes_two_runs
    assert_raises(ArgumentError) { diff('latest') }
  end

  private

  def row(id, evidence, ranked) = { id:, kind: KIND, evidence:, ranked: }

  def result(rows, run_id: 'r', sha256: 'f')
    { 'run_id' => run_id, 'corpus' => { 'sha256' => sha256 }, 'settings' => { 'limit' => 3, 'entities' => true },
      'git' => { 'commit' => 'abc' }, 'models' => { 'embedding' => 'lexical' }, 'metrics' => { 'all' => { 'questions' => rows.size } } }
  end

  def stored(rows, **) = { result: result(rows, **), rows: }

  def compare(before, after, k: 2) = B::Paired.compare(stored(before), stored(after), k:)

  # One question's evidence, and its ranking in each run
  def moved(evidence, before, after) = compare([row('q1', evidence, before)], [row('q1', evidence, after)])

  def report(before, after) = B::Paired::Text.report(result(before), result(after), compare(before, after))

  def assert_refused(message, first, second, k: 2)
    assert_match(message, assert_raises(ArgumentError) { B::Paired.compare(first, second, k:) }.message)
  end

  def diff(*argv) = B::CommandLine.diff(argv, out: StringIO.new)

  # Two stored runs, "a" and "b", and the options that find them
  def in_store(first, second)
    Dir.mktmpdir do |directory|
      store = B::Store.new(directory)
      { 'a' => first, 'b' => second }.each do |run_id, rows|
        store.write(result(rows, run_id:))
        File.write(store.log_path(run_id), rows.map { JSON.generate({ event: 'question', **it }) }.join("\n"))
      end
      yield ['--results-dir', directory, '--k', '2']
    end
  end
end
