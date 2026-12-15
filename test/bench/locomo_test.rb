# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The LoCoMo adapter, on a made-up conversation in LoCoMo's format (the
# dataset itself is never in the repository)
class BenchLocomoTest < Minitest::Test
  L = HTM::Bench::Adapters::Locomo

  def test_a_conversation_becomes_a_corpus
    corpus = L.new.build(sample, fingerprint: 'f')

    assert_equal 'locomo-conv-1', corpus.name
    assert_equal [Time.utc(2023, 5, 8, 13, 56), Time.utc(2023, 5, 8, 13, 57)], corpus.turns.first(2).map(&:time)
    assert_equal 'Bo: Look at this [shares a photo: a red kite]', corpus.turns.last.content
    assert_equal [{ 'name' => 'Ana', 'type' => 'person' }, { 'name' => 'Bo', 'type' => 'person' }], corpus.entities
    assert_includes corpus.description, 'CC BY-NC 4.0'
  end

  def test_questions_map_categories_and_clean_their_evidence
    questions = L.new.build(sample, fingerprint: 'f').questions.to_h { [it.id, it] }

    assert_equal %w[q1 q2 q4], questions.keys
    assert_equal %w[D1:1 D2:1], questions['q1'].evidence
    assert_equal 'multi_session', questions['q1'].kind
    assert_equal '2023', questions['q2'].answer
    assert_equal Date.new(2023, 5, 10), questions['q2'].reference_date
    assert_equal ['abstention', [], L::NOT_MENTIONED], [questions['q4'].kind, questions['q4'].evidence, questions['q4'].answer]
  end

  def test_a_repeated_turn_is_left_out_and_its_evidence_moves_to_the_first
    corpus = L.new.build(sample, fingerprint: 'f')

    refute_includes corpus.turns.map(&:id), 'D1:3'
    assert_equal %w[D1:2], corpus.questions[1].evidence
  end

  def test_session_dates_are_read_as_utc
    assert_raises(ArgumentError) { L.new.moment('yesterday') }
    assert_equal Time.utc(2022, 12, 17, 11, 1), L.new.moment('11:01 am on 17 December, 2022')
    assert_equal Time.utc(2022, 12, 17, 0, 5), L.new.moment('12:05 am on 17 December, 2022')
  end

  private

  def sample
    { 'sample_id' => 'conv-1',
      'conversation' => {
        'speaker_a' => 'Ana', 'speaker_b' => 'Bo',
        'session_1_date_time' => '1:56 pm on 8 May, 2023',
        'session_1' => [{ 'speaker' => 'Ana', 'dia_id' => 'D1:1', 'text' => 'I painted a sunrise.' },
                        { 'speaker' => 'Bo', 'dia_id' => 'D1:2', 'text' => 'Nice!' },
                        { 'speaker' => 'Bo', 'dia_id' => 'D1:3', 'text' => 'Nice!' }],
        'session_2_date_time' => '9:00 am on 9 May, 2023',
        'session_2' => [{ 'speaker' => 'Bo', 'dia_id' => 'D2:1', 'text' => 'Look at this', 'blip_caption' => 'a red kite' }]
      },
      'qa' => [{ 'question' => 'What did Ana paint, and what did Bo show?', 'answer' => 'A sunrise; a kite',
                 'evidence' => ['D1:1; D2:1'], 'category' => 1 },
               { 'question' => 'When did Ana paint?', 'answer' => 2023, 'evidence' => ['D1:3', 'D1:2'], 'category' => 2 },
               { 'question' => 'Lost?', 'answer' => 'x', 'evidence' => ['D9:9', 'D'], 'category' => 4 },
               { 'question' => 'What did Bo bake?', 'adversarial_answer' => 'bread', 'evidence' => ['D1:2'], 'category' => 5 }] }
  end
end
