# frozen_string_literal: true

require_relative 'test_helper'

# HTM::DomainImport and HTM::Vocabulary: storing an imported taxonomy
class VocabularyTest < Minitest::Test
  STANDARDS = File.expand_path('fixtures/standards', __dir__)
  MESH      = "#{STANDARDS}/mesh_desc2026_cut.xml".freeze

  def setup
    skip_without_database
    @name = "vocabulary_test_#{SecureRandom.hex(4)}"
  end

  def teardown = HTM::Vocabulary.remove(@name)

  def test_importing_the_same_file_twice_changes_nothing
    first  = import
    stored = rows
    second = import

    assert_equal({ vocabulary: @name, read: 22, inserted: 22, updated: 0, unchanged: 0, absent: 0, renamed: 0 }, first.to_h)
    assert_equal({ vocabulary: @name, read: 22, inserted: 0, updated: 0, unchanged: 22, absent: 0, renamed: 0 }, second.to_h)
    assert_equal stored, rows
  end

  def test_a_term_is_stored_with_its_path_and_names
    import
    down = terms.first(external_id: 'D004314')

    assert_equal 'Down Syndrome', down.label
    assert_equal 3, down.extra_paths.size
    assert_includes down.names, 'trisomy 21'
  end

  def test_terms_of_one_path_are_told_apart_by_their_identifier
    import

    assert_equal(%w[cytochromes-c cytochromes-c-d045305],
                 terms.where(external_id: %w[D045304 D045305]).order(:external_id).select_map(:path).map { it.split(':').last })
  end

  def test_a_new_edition_updates_what_changed_and_keeps_what_is_gone
    HTM::Vocabulary.store(@name, [term('1', 'One'), term('2', 'Two'), term('3', 'Three')])
    ids    = terms.select_hash(:external_id, :id)
    result = HTM::Vocabulary.store(@name, [term('1', 'One'), term('2', 'Zwei'), term('4', 'Four')])

    assert_equal({ read: 3, inserted: 1, updated: 1, unchanged: 1, absent: 1 }, result.to_h.except(:vocabulary, :renamed))
    assert_equal ids['2'], terms.first(external_id: '2', label: 'Zwei').id
    assert_equal 4, HTM::Vocabulary.stored[@name]
  end

  def test_an_identifier_given_twice_is_stored_once
    assert_equal 1, HTM::Vocabulary.store(@name, [term('1', 'One'), term('1', 'Uno')]).counts.read
  end

  def test_a_file_that_fails_half_way_stores_nothing
    broken = Enumerator.new do |found|
      found << term('1', 'One')
      raise HTM::DomainError, 'line 2 is not usable'
    end

    assert_raises(HTM::DomainError) { HTM::Vocabulary.store(@name, broken) }
    assert_equal 0, terms.count
  end

  def test_what_cannot_be_loaded_is_refused
    assert_raises(HTM::DomainError) { HTM::Vocabulary.store('My Terms', []) }
    assert_match(/Cannot load a profile/, assert_raises(HTM::DomainError) { HTM::DomainImport.run(:linkml, 'f', as: :profile, name: 'x') }.message)
  end

  private

  def import = HTM::DomainImport.run(:mesh, MESH, as: :vocabulary, name: @name)

  def terms = HTM::Models::VocabularyTerm.of(@name)

  def rows = terms.order(:id).all.map(&:values)

  def term(id, label) = HTM::Domain::Term.new(external_id: id, label:)
end
