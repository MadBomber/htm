# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The deterministic stand-ins: the lexical embedding, the keyword tagger,
# the name list and the sentence splitter
class BenchDeterministicTest < Minitest::Test
  E = HTM::Bench::LexicalEmbedding
  D = HTM::Bench::Deterministic

  def test_the_embedding_is_the_same_every_time_and_of_length_one
    vector = E.embed('The gimbal mount cracked')

    assert_equal vector, E.embed('The gimbal mount cracked')
    assert_equal E::DIMENSIONS, vector.size
    assert_in_delta 1.0, Math.sqrt(vector.sum { it * it })
  end

  def test_texts_sharing_words_are_closer_than_texts_that_do_not
    query = E.embed('cracked gimbal')

    assert_operator cosine(query, E.embed('The gimbal mount cracked')), :>, cosine(query, E.embed('Battery packs arrived'))
  end

  def test_terms_drop_stopwords_and_endings
    assert_equal %w[turbin inspect], E.terms('The turbines were inspected')
  end

  def test_the_tag_lexicon_tags_a_text_by_its_keywords
    tagger = D::TagLexicon.new('fleet:hardware' => ['gimbal', 'spare airframe'], 'finance' => ['budget'])

    assert_equal ['fleet:hardware'], tagger.call('We bought a spare airframe')
    assert_empty tagger.call('A spare battery')
  end

  def test_the_gazetteer_finds_names_and_aliases_as_whole_words
    gazetteer = D::Gazetteer.new([{ 'name' => 'Mara Ellison', 'type' => 'person', 'aliases' => ['Mara'] }])

    assert_equal [{ 'text' => 'Mara', 'name' => 'Mara Ellison', 'type' => 'person', 'confidence' => 1.0 }],
                 gazetteer.call('Mara: fine.')
    assert_empty gazetteer.call('Tamara said so')
  end

  def test_the_sentence_splitter_gives_nothing_for_a_single_sentence
    assert_equal ['The first sentence is long enough.', 'The second one is long enough too.'],
                 D::SentenceSplitter.call('The first sentence is long enough. The second one is long enough too.')
    assert_empty D::SentenceSplitter.call('Only one sentence is here.')
  end

  private

  def cosine(first, second) = first.zip(second).sum { |a, b| a * b }
end
