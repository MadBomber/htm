# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'
require 'fileutils'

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

    assert_equal %w[conv-1/q1 conv-1/q2 conv-1/q4], questions.keys
    assert_equal %w[D1:1 D2:1], questions['conv-1/q1'].evidence
    assert_equal %w[multi_session conv-1], questions['conv-1/q1'].to_h.values_at(:kind, :subset)
    assert_equal '2023', questions['conv-1/q2'].answer
    assert_equal Date.new(2023, 5, 10), questions['conv-1/q2'].reference_date
    q4 = questions['conv-1/q4']

    assert_equal ['abstention', [], L::NOT_MENTIONED], [q4.kind, q4.evidence, q4.answer]
    assert_equal 1, L.new.build(sample, fingerprint: 'f').left_out
  end

  def test_a_repeated_turn_is_left_out_and_its_evidence_moves_to_the_first
    corpus = L.new.build(sample, fingerprint: 'f')

    refute_includes corpus.turns.map(&:id), 'D1:3'
    assert_equal %w[D1:2], corpus.questions[1].evidence
  end

  def test_the_file_gives_every_conversation_or_the_ones_named
    file = File.expand_path("../../tmp/locomo-test-#{Process.pid}.json", __dir__)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, JSON.generate([sample, sample.merge('sample_id' => 'conv-2')]))
    fingerprint = Digest::SHA256.file(file).hexdigest

    assert_equal %w[locomo-conv-1 locomo-conv-2], L.new.load(file).map(&:name)
    assert_equal %w[locomo-conv-2], L.new.load("#{file}#conv-2").map(&:name)
    assert_equal [fingerprint], L.new.load(file).map(&:fingerprint).uniq
    assert_raises(ArgumentError) { L.new.load("#{file}#conv-9") }
  ensure
    FileUtils.rm_f(file)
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
