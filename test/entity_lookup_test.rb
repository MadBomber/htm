# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::EntityLookup: from a name, an alias, an id or a query to known entities
class EntityLookupTest < Minitest::Test
  include EntityTestSupport

  # Counts the SQL statements Sequel logs
  class QueryCounter
    attr_reader :count

    def initialize = @count = 0
    def info(*) = @count += 1
    def debug(*) = nil
    def warn(*) = nil
    def error(*) = nil
  end

  def test_word_runs_are_the_consecutive_words_up_to_the_phrase_length
    runs = HTM::EntityLookup::Phrases.word_runs(%w[dr. chen said])

    assert_equal ['dr.', 'dr. chen', 'dr. chen said', 'chen', 'chen said', 'said'], runs.uniq
    assert_equal HTM::EntityLookup::Phrases::MAX_PHRASE_WORDS, HTM::EntityLookup::Phrases.word_runs(%w[a b c d e f g h]).map { it.split.size }.max
    assert_empty HTM::EntityLookup::Phrases.word_runs([])
  end

  def test_phrases_are_word_runs_with_and_without_edge_punctuation
    phrases = HTM::EntityLookup::Phrases.of("What did Dr. Chen's team say?")

    assert_includes phrases, 'Dr. Chen'
    assert_includes phrases, "Dr. Chen's"
    assert_includes phrases, 'say'
    assert_includes phrases, 'say?'
    assert_equal phrases.uniq, phrases
  end

  def test_phrases_are_bounded_and_blank_text_has_none
    longest = HTM::EntityLookup::Phrases.of((1..100).map { "w#{it}" }.join(' ')).map { it.split.size }.max

    assert_equal HTM::EntityLookup::Phrases::MAX_PHRASE_WORDS, longest
    assert_empty HTM::EntityLookup::Phrases.of(nil)
    assert_empty HTM::EntityLookup::Phrases.of("  ")
  end

  def test_candidates_by_name_alias_id_and_record
    alice = entity('Alice Chen')
    alice.add_alias(named('Dr. Chen'))

    [alice.name, alice.name.upcase, named('Dr. Chen'), alice.id, alice.id.to_s, alice].each do |ref|
      assert_equal [alice.id], HTM::EntityLookup.candidates(ref).map(&:id), "for #{ref.inspect}"
    end
    assert_empty HTM::EntityLookup.candidates(named('Nobody'))
    assert_empty HTM::EntityLookup.candidates('')
    assert_empty HTM::EntityLookup.candidates(0)
  end

  def test_merged_names_and_records_give_the_canonical_entity
    alice = entity('Alice Chen')
    duplicate = entity('A. Chen')
    duplicate.merge_into!(alice)

    assert_equal [alice.id], HTM::EntityLookup.candidates(duplicate.name).map(&:id)
    assert_equal [alice.id], HTM::EntityLookup.candidates(duplicate).map(&:id)
    assert_equal [alice.id], HTM::EntityLookup.candidates(duplicate.id).map(&:id)
  end

  def test_a_shared_name_has_several_candidates_until_the_type_is_given
    planet  = entity('Mercury', type: 'location')
    element = entity('Mercury', type: 'product')

    assert_equal [planet.id, element.id].sort, HTM::EntityLookup.candidates(planet.name).map(&:id).sort
    assert_nil HTM::EntityLookup.find(planet.name)
    assert_equal element.id, HTM::EntityLookup.find(planet.name, type: :product).id
    error = assert_raises(HTM::EntityError) { HTM::EntityLookup.find!(planet.name) }
    assert_match(/names 2 entities/, error.message)
  end

  def test_find_bang_raises_for_an_unknown_entity
    assert_raises(HTM::NotFoundError) { HTM::EntityLookup.find!(named('Nobody')) }
    assert_nil HTM::EntityLookup.find(named('Nobody'))
  end

  def test_named_in_finds_names_and_aliases_as_whole_words
    alice  = entity('Alice Chen')
    globex = entity('Globex', type: 'organization')
    globex.add_alias(named('GBX'))

    found = HTM::EntityLookup.named_in("what did #{alice.name.downcase} tell #{named('GBX')}'s board?")

    assert_equal [alice.id, globex.id].sort, found.map(&:id).sort
    assert_empty HTM::EntityLookup.named_in("x#{alice.name}")
  end

  def test_named_in_gives_the_canonical_entity_once
    alice = entity('Alice Chen')
    duplicate = entity('A. Chen')
    duplicate.merge_into!(alice)

    assert_equal [alice.id], HTM::EntityLookup.named_in("#{duplicate.name} and #{alice.name}").map(&:id)
  end

  def test_named_in_costs_one_query_when_nothing_is_named_and_none_for_blank_text
    assert_equal(1, queries { assert_empty HTM::EntityLookup.named_in("nothing known here #{@marker}") })
    assert_equal(0, queries { assert_empty HTM::EntityLookup.named_in(" ") })
  end

  def test_by_node_lists_canonical_entities_by_name_in_one_query
    alice = entity('Alice Chen')
    duplicate = entity('A. Chen')
    globex = entity('Globex', type: 'organization')
    both = node('Alice Chen and A. Chen at Globex')
    bare = node('nobody here')
    [alice, duplicate, globex].each { mention(both, it) }
    duplicate.merge_into!(alice)

    found = nil
    assert_equal(1, queries { found = HTM::EntityLookup.by_node([both.id, bare.id]) })

    assert_equal [both.id], found.keys
    assert_equal [{ id: alice.id, name: alice.name, type: 'person' }, { id: globex.id, name: globex.name, type: 'organization' }],
                 found[both.id]
    assert_empty HTM::EntityLookup.by_node([])
  end

  def test_by_node_leaves_out_soft_deleted_entities
    alice = entity('Alice Chen')
    about = node('Alice Chen was here')
    mention(about, alice)
    alice.soft_delete!

    assert_empty HTM::EntityLookup.by_node([about.id])
  end

  # names only

  def test_a_number_is_an_id_only_where_ids_are_taken
    alice = entity('Alice Chen')
    digits = alice.id.to_s

    assert_equal alice.id, HTM::EntityLookup.find(digits).id
    assert_nil HTM::EntityLookup::ByName.find(digits)
    assert_empty HTM::EntityLookup::ByName.candidates(alice.id)
    assert_equal alice.id, HTM::EntityLookup::ByName.find(alice.name).id
  end

  def test_first_mention_reads_a_number_as_a_topic_not_an_entity_id
    alice = entity('Alice Chen')
    mention(node('Alice Chen spoke'), alice)
    htm = HTM.new(robot_name: "lookup-#{@marker}")

    answer = htm.first_mention(alice.id.to_s)

    assert_nil answer[:entity]
    assert_equal alice.id, htm.first_mention(alice.name)[:entity][:id]
  ensure
    HTM::Models::Robot.where(name: "lookup-#{@marker}").delete
  end

  # named_in: scripts, case and symbols

  def test_named_in_finds_names_in_a_script_written_without_spaces
    exactly('田中' => 'person', '東京' => 'location') do |tanaka, tokyo|
      assert_equal [tanaka.id, tokyo.id].sort, (named_ids('田中さんは東京に行った') & [tanaka.id, tokyo.id]).sort
    end
  end

  def test_named_in_takes_a_short_name_only_as_written
    exactly('Go' => 'product', 'IBM' => 'organization', 'Globex' => 'organization') do |go, ibm, globex|
      refute_includes named_ids('where did we go for lunch'), go.id
      refute_includes named_ids('the ibm deal'), ibm.id
      assert_includes named_ids('Is Go fast?'), go.id
      assert_includes named_ids("What about IBM's offer"), ibm.id
      assert_includes named_ids('the GLOBEX deal'), globex.id
    end
  end

  def test_named_in_does_not_take_a_symbol_name_for_its_first_letter
    exactly('C' => 'product') do |c|
      ['is c++ hard', 'Is C++ hard', 'what about C#?'].each { refute_includes named_ids(it), c.id, it }
      ['I like C.', 'C, mostly', 'why (C)?'].each { assert_includes named_ids(it), c.id, it }
    end
  end

  def test_named_in_takes_a_short_alias_only_as_written
    globex = entity('Globex', type: 'organization')
    globex.add_alias('Gx')

    refute_includes named_ids('the gx deal'), globex.id
    assert_includes named_ids('the Gx deal'), globex.id
  ensure
    HTM::Models::EntityAlias.where(alias: 'Gx').delete
  end

  def test_named_in_compares_case_as_postgresql_does
    istanbul = entity('İstanbul', type: 'location')

    assert_includes named_ids("a trip to #{istanbul.name}"), istanbul.id
  end

  def test_spaceless_runs_are_cut_into_every_short_piece
    grams = HTM::EntityLookup::Grams.of('田中さん went to 東京')

    assert_equal %w[田 田中 田中さ 田中さん 中 中さ 中さん さ さん ん 東 東京 京], grams
    assert_empty HTM::EntityLookup::Grams.of('no such script')
    assert_operator HTM::EntityLookup::Grams.of('中' * 500).size, :<=, HTM::EntityLookup::Grams::MAX_GRAM_CHARS
  end

  def test_as_written_needs_a_short_word_to_stand_alone_in_its_own_case
    lookup = HTM::EntityLookup::Phrases

    assert lookup.as_written?('Is Go fast?', 'Go')
    refute lookup.as_written?('where did we go', 'Go')
    refute lookup.as_written?('Is C++ hard', 'C')
    assert lookup.as_written?('where did we go', 'Gopher')
    assert lookup.as_written?('where did we go', 'Go Team')
    assert lookup.as_written?('田中さん', '田中')
  end

  private

  # Entities with exactly these names (name => type), yielded in order; nothing is left behind
  def exactly(names)
    HTM.db.transaction(rollback: :always) do
      yield(*names.map { |name, type| HTM::Models::Entity.create(name:, entity_type: type) })
    end
  end

  def named_ids(text) = HTM::EntityLookup.named_in(text).map(&:id)

  # How many SQL statements the block runs
  def queries
    counter = QueryCounter.new
    HTM.db.loggers << counter
    yield
    counter.count
  ensure
    HTM.db.loggers.delete(counter)
  end
end
