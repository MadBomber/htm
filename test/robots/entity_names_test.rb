# frozen_string_literal: true

require_relative '../test_helper'

# HTM::Robots::EntityNames: the rules by which two names are obviously one entity
class RobotsEntityNamesTest < Minitest::Test
  NAMES = HTM::Robots::EntityNames

  def test_fold_drops_case_periods_and_apostrophes
    assert_equal 'acme', NAMES.fold('A.C.M.E.')
    assert_equal 'obrien', NAMES.fold("O'Brien")
  end

  def test_fold_turns_other_punctuation_into_word_breaks
    assert_equal 'smith jones', NAMES.fold('Smith-Jones')
    assert_equal 'acme inc', NAMES.fold('  Acme,  Inc. ')
    assert_equal %w[acme inc], NAMES.words('Acme, Inc.')
  end

  def test_same_spelling_ignores_case_punctuation_and_spacing
    assert names('ACME, Inc.', 'Acme Inc').same_spelling?
    refute names('Acme Inc', 'Acme').same_spelling?
    refute names('...', '!!!').same_spelling?
  end

  SYMBOL_PAIRS = [['C', 'C++'], ['C', 'C#'], ['C++', 'C#'], ['.NET', 'Net'], ['A*', 'A'], ['AT&T', 'AT T'], ['Yahoo!', 'Yahoo']].freeze

  def test_names_differing_in_a_meaningful_symbol_are_not_the_same_spelling
    SYMBOL_PAIRS.each do |first, second|
      refute names(first, second).same_spelling?, "#{first} / #{second}"
      %w[product person organization].each { assert_nil NAMES.obvious_rule(first, second, type: it), "#{first} / #{second} (#{it})" }
    end
  end

  def test_no_rule_merges_names_that_differ_in_a_symbol
    assert_nil NAMES.obvious_rule('Dr. Alice C++', 'Alice C', type: 'person')
    assert_nil NAMES.obvious_rule('C++ Inc', 'C', type: 'organization')
    assert_nil NAMES.obvious_rule('C# Corp', 'C++ Corporation', type: 'organization')
    assert_equal :legal_suffix, NAMES.obvious_rule('AT&T Inc.', 'AT&T', type: 'organization')
  end

  def test_same_spelling_ignores_periods_commas_apostrophes_and_hyphens_for_spaces
    [['Acme, Inc.', 'ACME Inc'], ["O'Brien", 'OBrien'], ['Jean-Luc Picard', 'jean luc  picard'], ['A.C.M.E.', 'acme'],
     ['Coca‑Cola', 'Coca Cola']].each do |first, second|
      assert names(first, second).same_spelling?, "#{first} / #{second}"
    end
  end

  def test_symbols_lists_what_spelling_does_not_ignore
    assert_equal %w[+ +], NAMES.symbols('C++')
    assert_empty NAMES.symbols("Jean-Luc O'Brien, Jr.")
  end

  def test_conflict_between_two_legal_forms_of_one_name
    assert names('Acme Inc', 'Acme Ltd').conflict?('organization')
    refute names('Acme Inc', 'Acme Incorporated').conflict?('organization')
    refute names('Acme Inc', 'Acme').conflict?('organization')
    refute names('Acme Inc', 'Apex Ltd').conflict?('organization')
    refute names('Acme Inc', 'Acme Ltd').conflict?('product')
  end

  def test_conflict_between_two_titles_of_one_surname
    assert names('Mr. Chen', 'Mrs. Chen').conflict?('person')
    refute names('Mr. Chen', 'Mr Chen').conflict?('person')
    refute names('Mr. Chen', 'Chen').conflict?('person')
    refute names('Dr. Alice Chen', 'Mr. Alice Chen').conflict?('person')
    refute names('Mr. Chen', 'Mrs. Ruiz').conflict?('person')
  end

  def test_families_conflict_when_any_two_of_their_names_do
    assert NAMES.families_conflict?(['Acme', 'Acme Inc'], ['Acme Ltd'], type: 'organization')
    refute NAMES.families_conflict?(['Acme', 'Acme Inc'], ['Acme Incorporated'], type: 'organization')
  end

  def test_without_honorifics_drops_leading_titles_only
    assert_equal %w[alice chen], NAMES.without_honorifics('Prof. Dr. Alice Chen')
    assert_equal %w[alice dr chen], NAMES.without_honorifics('Alice Dr Chen')
  end

  def test_same_person_with_and_without_a_title
    assert names('Dr. Alice Chen', 'Alice Chen').same_person?
    assert names('Mr Bob Ruiz', 'Dr. Bob Ruiz').same_person?
    refute names('Dr. Alice Chen', 'Dr. Adam Chen').same_person?
    refute names('Dr.', 'Mr.').same_person?
  end

  def test_a_title_and_one_word_do_not_identify_a_person
    refute names('Mr. Chen', 'Mrs. Chen').same_person?
    refute names('Dr. Chen', 'Mr. Chen').same_person?
    refute names('Dr. Chen', 'Chen').same_person?
  end

  def test_no_rule_merges_a_title_and_one_word
    assert_nil NAMES.obvious_rule('Mr. Chen', 'Mrs. Chen', type: 'person')
    assert_nil NAMES.obvious_rule('Dr. Chen', 'Mr. Chen', type: 'person')
    assert_nil NAMES.obvious_rule('Dr. Chen', 'Chen', type: 'person')
    assert_equal :spelling, NAMES.obvious_rule('Dr. Chen', 'DR Chen', type: 'person')
  end

  def test_organization_splits_off_the_legal_form
    assert_equal [%w[acme], 'corp'], NAMES.organization('Acme Corporation')
    assert_equal [%w[acme widgets], nil], NAMES.organization('Acme Widgets')
    assert_equal [%w[co], nil], NAMES.organization('Co')
  end

  def test_same_organization_when_one_leaves_out_the_legal_form
    assert names('Acme Corp', 'Acme').same_organization?
    assert names('Acme Corp.', 'ACME Corporation').same_organization?
  end

  def test_same_organization_refuses_two_different_legal_forms
    refute names('Acme Inc', 'Acme Ltd').same_organization?
    refute names('Acme Corp', 'Apex Corp').same_organization?
  end

  def test_obvious_rule_names_the_rule_that_matched
    assert_equal :spelling, NAMES.obvious_rule('Globex, Inc.', 'globex inc', type: 'organization')
    assert_equal :honorific, NAMES.obvious_rule('Dr. Alice Chen', 'Alice Chen', type: :person)
    assert_equal :legal_suffix, NAMES.obvious_rule('Globex Inc', 'Globex', type: 'organization')
  end

  def test_obvious_rule_applies_each_rule_to_its_own_type
    assert_nil NAMES.obvious_rule('Dr. Pepper', 'Pepper', type: 'product')
    assert_nil NAMES.obvious_rule('Alice Co', 'Alice', type: 'person')
    assert_nil NAMES.obvious_rule('Alice Chen', 'Alice Chan', type: 'person')
  end

  # candidate rule: one name contained in the other

  def test_bare_words_drop_what_the_type_ignores
    assert_equal %w[chen], NAMES.bare_words('Prof. Dr. Chen', type: 'person')
    assert_equal %w[acme], NAMES.bare_words('Acme, Incorporated', type: :organization)
    assert_equal %w[dr pepper], NAMES.bare_words('Dr. Pepper', type: 'product')
    assert_equal %w[alice co], NAMES.bare_words('Alice Co', type: 'person')
    assert_equal %w[co], NAMES.bare_words('Co', type: 'organization')
    assert_empty NAMES.bare_words('Dr.', type: 'person')
  end

  def test_covers_takes_whole_words_and_initials
    assert NAMES.covers?(%w[alice chen], %w[chen])
    assert NAMES.covers?(%w[alice chen], %w[a chen])
    refute NAMES.covers?(%w[alice chen], %w[al chen])
    refute NAMES.covers?(%w[a chen], %w[alice chen])
  end

  def test_contained_names_of_one_organization
    assert NAMES.contained?('Acme', 'Acme Inc', type: 'organization')
    assert NAMES.contained?('Acme Inc', 'Acme Incorporated', type: 'organization')
    assert NAMES.contained?('Globex', 'Globex Inc', type: 'organization')
    assert NAMES.contained?('Acme Inc', 'Acme Ltd', type: 'organization')
  end

  def test_contained_names_of_one_person
    assert NAMES.contained?('A. Chen', 'Alice Chen', type: 'person')
    assert NAMES.contained?('Dr. Chen', 'Alice Chen', type: 'person')
    assert NAMES.contained?('Dr. Alice Chen', 'Alice Chen', type: 'person')
    assert NAMES.contained?('Alice Chen', 'Chen', type: 'person')
  end

  def test_a_shared_word_alone_is_not_containment
    refute NAMES.contained?('Alice Chen', 'Bob Chen', type: 'person')
    refute NAMES.contained?('Alice Chen', 'Alice Cooper', type: 'person')
    refute NAMES.contained?('Bank of America', 'Bank of England', type: 'organization')
    refute NAMES.contained?('New York', 'New Zealand', type: 'place')
    refute NAMES.contained?('Dr. Chen', 'Dr. Smith', type: 'person')
    refute NAMES.contained?('Acme Inc', 'Apex Inc', type: 'organization')
  end

  def test_containment_needs_a_shared_whole_word
    refute NAMES.contained?('A. C.', 'Alice Chen', type: 'person')
    refute NAMES.contained?('X', 'Xerox', type: 'organization')
    refute NAMES.contained?('Dr.', 'Mr.', type: 'person')
  end

  def test_contained_names_are_not_obvious_unless_a_rule_says_so
    assert_equal :legal_suffix, NAMES.obvious_rule('Acme', 'Acme Inc', type: 'organization')
    assert_equal :legal_suffix, NAMES.obvious_rule('Acme Inc', 'Acme Incorporated', type: 'organization')
    assert_equal :legal_suffix, NAMES.obvious_rule('Globex', 'Globex Inc', type: 'organization')
    assert_equal :honorific, NAMES.obvious_rule('Dr. Alice Chen', 'Alice Chen', type: 'person')
    assert_nil NAMES.obvious_rule('A. Chen', 'Alice Chen', type: 'person')
    assert_nil NAMES.obvious_rule('Dr. Chen', 'Alice Chen', type: 'person')
    assert_nil NAMES.obvious_rule('Chen', 'Alice Chen', type: 'person')
  end

  private

  def names(first, second) = NAMES::Pair.new(first:, second:)
end
