# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# What a run prints while it goes, from fake events and a fake clock
class BenchProgressTest < Minitest::Test
  B = HTM::Bench

  def setup
    @now = 0
    @out = StringIO.new
    @progress = B::Progress.new(@out, corpora: 2, interval: 30, clock: -> { @now })
  end

  def test_durations
    { 0 => '0s', 42.4 => '42s', 59.6 => '1m 00s', 303 => '5m 03s', 3600 => '1h 00m', 13_361 => '3h 42m' }.each do |seconds, text|
      assert_equal text, B::Progress.duration(seconds)
    end
  end

  def test_the_rest_is_estimated_at_the_pace_so_far
    assert_in_delta 90.0, B::Progress.remaining(1, 10, 10)
  end

  def test_a_stage_prints_at_most_one_line_per_interval
    start(turns: 10)
    4.times { turn(after: 10) }

    assert_equal ['conv-30 (1 of 2): storing 10 turns, then asking 2 questions',
                  '  turns 3/10 (30%), 30s so far, about 1m 10s left for turns'], lines
  end

  def test_the_questions_are_timed_on_their_own
    start(turns: 1)
    turn(after: 100)
    @progress.call(event: 'ingested', turns: 1, seconds: 100.0)
    2.times { question(after: 40) }
    @progress.call(event: 'asked', questions: 2, seconds: 80.0)

    assert_equal ['  stored 1 turns in 1m 40s', '  questions 1/2 (50%), 40s so far, about 40s left for questions',
                  '  asked 2 questions in 1m 20s'], lines.drop(1)
  end

  def test_the_next_conversation_is_counted
    2.times { start(turns: 1) }

    assert_includes lines.last, '(2 of 2)'
  end

  def test_an_unknown_event_is_ignored
    @progress.call(event: 'other')

    assert_empty @out.string
  end

  private

  def lines = @out.string.lines(chomp: true)

  def start(turns:) = @progress.call(event: 'start', corpus: 'conv-30', turns:, questions: 2, database: 'htm_bench')

  def turn(after:)
    @now += after
    @progress.call(event: 'turn', id: 'D1:1', seconds: after)
  end

  def question(after:)
    @now += after
    @progress.call(event: 'question', id: 'q1', kind: 'temporal')
  end
end
