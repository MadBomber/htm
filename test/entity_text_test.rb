# frozen_string_literal: true

require_relative 'test_helper'

# HTM::EntityText: name and type normalization, and finding names in text.
# Pure string functions; no database, no LLM.
class EntityTextTest < Minitest::Test
  TEXT = 'Dr. Chen left Acme Corp for Globex in Berlin.'

  def test_normalize_name_collapses_whitespace_and_composes_unicode
    assert_equal 'Alice Chen', HTM::EntityText.normalize_name("  Alice\n\t Chen ")
    assert_equal "Zoë", HTM::EntityText.normalize_name("Zoë")
    assert_equal '', HTM::EntityText.normalize_name(nil)
  end

  def test_normalize_type_is_lowercase_snake_case
    assert_equal 'work_of_art', HTM::EntityText.normalize_type(' Work of-Art ')
    assert_equal 'person', HTM::EntityText.normalize_type(:Person)
  end

  def test_locate_finds_whole_words_whatever_the_case_and_spacing
    assert_equal({ start_offset: 14, end_offset: 23 }, HTM::EntityText.locate(TEXT, 'acme corp'))
    assert_equal({ start_offset: 5, end_offset: 16 }, HTM::EntityText.locate("From Acme\n  Corp today", 'Acme Corp'))
  end

  def test_locate_counts_characters_not_bytes
    assert_equal({ start_offset: 6, end_offset: 12 }, HTM::EntityText.locate("Zoë & Globex", 'Globex'))
  end

  def test_locate_is_nil_when_the_text_is_absent_or_inside_a_word
    missing = { start_offset: nil, end_offset: nil }

    assert_equal missing, HTM::EntityText.locate(TEXT, 'Initech')
    assert_equal missing, HTM::EntityText.locate('The Globexian empire', 'Globex')
    assert_equal missing, HTM::EntityText.locate(nil, 'Globex')
    assert_equal missing, HTM::EntityText.locate(TEXT, ' ')
  end

  # scripts, normalization forms and spaces

  def test_locate_finds_a_name_in_a_script_written_without_spaces
    text = '田中さんは東京に行った'

    assert_equal({ start_offset: 0, end_offset: 2 }, HTM::EntityText.locate(text, '田中'))
    assert_equal({ start_offset: 5, end_offset: 7 }, HTM::EntityText.locate(text, '東京'))
    assert_equal({ start_offset: 0, end_offset: 6 }, HTM::EntityText.locate('Tanakaさんは来た', 'Tanaka'))
    assert_equal({ start_offset: 7, end_offset: 12 }, HTM::EntityText.locate('ฉันอยู่ที่ไทยแล', 'ที่ไท'))
    assert_equal({ start_offset: nil, end_offset: nil }, HTM::EntityText.locate('Tanakasan came', 'Tanaka'))
  end

  def test_locate_gives_offsets_in_the_content_as_stored_when_it_is_not_composed
    decomposed = "Hi José, meet Zoë and José"

    found = HTM::EntityText.locate(decomposed, "José")
    zoe = HTM::EntityText.locate(decomposed, "Zoë")

    assert_equal({ start_offset: 3, end_offset: 8 }, found)
    assert_equal "José", decomposed[found[:start_offset]...found[:end_offset]]
    assert_equal "Zoë", decomposed[zoe[:start_offset]...zoe[:end_offset]]
    assert_equal({ start_offset: nil, end_offset: nil }, HTM::EntityText.locate(decomposed, 'Jose'))
  end

  def test_locate_finds_a_decomposed_name_in_composed_content
    assert_equal({ start_offset: 3, end_offset: 7 }, HTM::EntityText.locate("Hi José!", "José"))
  end

  def test_locate_takes_any_unicode_whitespace_between_the_words_of_a_name
    assert_equal({ start_offset: 0, end_offset: 10 }, HTM::EntityText.locate("Alice Chen spoke", 'Alice Chen'))
    assert_equal({ start_offset: 0, end_offset: 11 }, HTM::EntityText.locate("Alice \nChen spoke", "Alice Chen"))
  end

  def test_normalize_name_writes_every_hyphen_as_a_hyphen_minus
    assert_equal 'scRNA-seq', HTM::EntityText.normalize_name("scRNA\u2011seq")
    assert_equal 'trisomy 14-17', HTM::EntityText.normalize_name("trisomy 14\u201317")
    assert_equal 'A - B', HTM::EntityText.normalize_name("A \u2212 B")
  end

  def test_locate_matches_a_hyphen_written_any_way
    found = HTM::EntityText.occurrence("We ran scRNA\u2011seq twice", 'scRNA-seq')

    assert_equal({ surface_text: 'scRNA-seq', start_offset: 7, end_offset: 16 }, found)
    assert_equal({ start_offset: 2, end_offset: 5 }, HTM::EntityText.locate("x a-b y", "a\u2010b"))
    assert_equal({ start_offset: nil, end_offset: nil }, HTM::EntityText.locate('a+b', 'a-b'))
  end

  def test_find_name_gives_the_text_composed_and_the_offsets_as_stored
    found = HTM::EntityText.find_name("Then José Ruiz spoke", ["José Ruiz"])

    assert_equal({ surface_text: "José Ruiz", start_offset: 5, end_offset: 15 }, found)
  end

  def test_locate_handles_names_ending_in_punctuation
    assert_equal({ start_offset: 0, end_offset: 10 }, HTM::EntityText.locate('Acme Corp. hired C++ people', 'Acme Corp.'))
    assert_equal({ start_offset: 17, end_offset: 20 }, HTM::EntityText.locate('Acme Corp. hired C++ people', 'C++'))
  end

  def test_find_name_reports_the_text_as_written
    found = HTM::EntityText.find_name('Later, ALICE  CHEN moved.', ['Alice Chen'])

    assert_equal({ surface_text: 'ALICE CHEN', start_offset: 7, end_offset: 18 }, found)
  end

  def test_find_name_prefers_the_longest_name
    found = HTM::EntityText.find_name('Chen met Alice Chen.', ['Chen', 'Alice Chen', ''])

    assert_equal 'Alice Chen', found[:surface_text]
  end

  def test_generic_reference_is_a_pronoun_or_a_bare_generic_noun
    ['she', 'He', ' THEY ', 'it', 'It.', 'the company', 'The  Team', 'our team', 'a customer', 'team', 'the', '"she"'].each do |text|
      assert HTM::EntityText.generic_reference?(text), "#{text.inspect} should be generic"
    end
  end

  def test_generic_reference_leaves_names_alone
    ['Alice Chen', 'IT Crowd', 'The Who', 'The Company Store', 'Team Rocket', 'Her Majesty', 'The Team Company', 'Acme',
     'the pgvector team', '', nil].each do |text|
      refute HTM::EntityText.generic_reference?(text), "#{text.inspect} should be a name"
    end
  end

  def test_find_name_needs_a_whole_word
    assert_nil HTM::EntityText.find_name('The Chengdu office opened.', ['Chen'])
    assert_nil HTM::EntityText.find_name(nil, ['Chen'])
    assert_nil HTM::EntityText.find_name('Chen', [])
  end
end
