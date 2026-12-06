# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'

# HTM::Models::Entity, EntityAlias and NodeEntity, with Node.mentioning and Node#entities
class EntityTest < Minitest::Test
  include EntityTestSupport

  # names and types

  def test_create_normalizes_name_and_type
    created = HTM::Models::Entity.create(name: "  Alice \n Chen #{@marker} ", entity_type: 'Person')

    assert_equal "Alice Chen #{@marker}", created.name
    assert_equal 'person', created.entity_type
  end

  def test_name_is_unique_per_type_whatever_the_case
    entity('Globex', type: 'organization')

    assert_raises(Sequel::UniqueConstraintViolation) { entity('GLOBEX', type: 'organization') }
    assert entity('Globex', type: 'product')
  end

  def test_of_type_filters_by_normalized_type
    person = entity('Alice Chen')
    entity('Globex', type: 'organization')

    found = HTM::Models::Entity.of_type(:Person).where(Sequel.like(:name, "%#{@marker}")).all

    assert_equal [person.id], found.map(&:id)
  end

  # aliases

  def test_add_alias_is_idempotent_whatever_the_case
    alice = entity('Alice Chen')

    first = alice.add_alias(named('Dr. Chen'))
    second = alice.add_alias(named('DR. CHEN'))

    assert_equal first.id, second.id
    assert_equal [named('Dr. Chen')], alice.aliases
  end

  def test_add_alias_ignores_the_name_and_blanks
    alice = entity('Alice Chen')

    assert_nil alice.add_alias(alice.name.upcase)
    assert_nil alice.add_alias('  ')
    assert_empty alice.aliases
  end

  def test_names_lists_the_name_then_the_aliases
    alice = entity('Alice Chen')
    alice.add_alias(named('A. Chen'))

    assert_equal [alice.name, named('A. Chen')], alice.names
  end

  # lookup

  def test_lookup_finds_by_name_whatever_the_case_and_spacing
    alice = entity('Alice Chen')

    assert_equal alice.id, HTM::Models::Entity.lookup("alice   chen #{@marker.downcase}").id
  end

  def test_lookup_finds_by_alias
    alice = entity('Alice Chen')
    alice.add_alias(named('Dr. Chen'))

    assert_equal alice.id, HTM::Models::Entity.lookup(named('dr. chen'), type: :person).id
  end

  def test_lookup_returns_nil_for_an_unknown_or_blank_name
    assert_nil HTM::Models::Entity.lookup(named('Nobody'))
    assert_nil HTM::Models::Entity.lookup('  ')
  end

  def test_lookup_is_ambiguous_across_types_without_a_type
    entity('Globex', type: 'organization')
    product = entity('Globex', type: 'product')

    assert_nil HTM::Models::Entity.lookup(named('Globex'))
    assert_equal product.id, HTM::Models::Entity.lookup(named('Globex'), type: :product).id
  end

  def test_lookup_prefers_a_name_to_an_alias
    chen = entity('Chen')
    entity('Alice Chen').add_alias(named('Chen'))

    assert_equal chen.id, HTM::Models::Entity.lookup(named('Chen'), type: :person).id
  end

  def test_lookup_skips_soft_deleted_entities
    alice = entity('Alice Chen')
    alice.soft_delete!

    assert_nil HTM::Models::Entity.lookup(alice.name)

    alice.restore!

    assert_equal alice.id, HTM::Models::Entity.lookup(alice.name).id
  end

  # merging

  def test_merge_makes_the_old_name_and_its_aliases_resolve_to_the_target
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    short.add_alias(named('Dr. Chen'))

    short.merge_into!(alice)

    assert_equal alice.id, HTM::Models::Entity.lookup(short.name, type: :person).id
    assert_equal alice.id, HTM::Models::Entity.lookup(named('Dr. Chen'), type: :person).id
    assert_predicate short, :merged?
  end

  def test_canonical_follows_the_chain_and_family_ids_cover_it
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    shorter = entity('Chen')
    shorter.merge_into!(short)
    short.merge_into!(alice)

    assert_equal alice.id, shorter.canonical.id
    assert_equal [alice.id, short.id, shorter.id].sort, alice.family_ids
    assert_equal [short.id, shorter.id].sort, short.family_ids
  end

  def test_merge_into_a_merged_entity_targets_its_canonical
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    short.merge_into!(alice)

    target = entity('Chen').merge_into!(short)

    assert_equal alice.id, target.id
  end

  def test_merge_into_itself_or_its_own_family_is_refused
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    short.merge_into!(alice)

    assert_raises(HTM::EntityError) { alice.merge_into!(alice) }
    assert_raises(HTM::EntityError) { alice.merge_into!(short) }
  end

  def test_merge_across_types_is_refused
    person = entity('Mercury')
    planet = entity('Mercury', type: 'location')

    error = assert_raises(HTM::EntityError) { person.merge_into!(planet) }

    assert_match(/person.*location|location.*person/, error.message)
    refute_predicate person.refresh, :merged?
  end

  def test_merge_reads_the_target_afresh_so_two_merges_cannot_form_a_cycle
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    stale_alice = HTM::Models::Entity[alice.id]
    stale_short = HTM::Models::Entity[short.id]
    short.merge_into!(alice)

    assert_raises(HTM::EntityError) { stale_alice.merge_into!(stale_short) }
    assert_nil alice.refresh.merged_into_id
  end

  def test_merge_locks_both_entities
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    locked = []
    HTM::Models::Entity.stub(:lock_for_merge, ->(ids) { locked << ids }) { short.merge_into!(alice) }

    assert_equal [[short.id, alice.id]], locked
    assert_equal([alice.id, short.id].sort, HTM::Models::Entity.db.transaction { HTM::Models::Entity.lock_for_merge([short.id, alice.id]) })
  end

  def test_family_names_cover_merged_entities_and_aliases
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    short.add_alias(named('Dr. Chen'))
    short.merge_into!(alice)

    assert_equal [alice.name, short.name, named('Dr. Chen')].sort, HTM::Models::Entity.family_names(alice.id).sort
  end

  def test_unmerge_restores_the_entity_with_its_own_mentions
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    memory = node('A. Chen leads billing')
    mention(memory, short)
    short.merge_into!(alice)

    assert_equal [memory.id], alice.nodes.select_map(:id)

    short.unmerge!

    assert_empty alice.nodes.select_map(:id)
    assert_equal [memory.id], short.nodes.select_map(:id)
    assert_equal short.id, HTM::Models::Entity.lookup(short.name, type: :person).id
  end

  def test_unmerge_is_refused_when_the_name_was_taken
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    short.merge_into!(alice)
    entity('A. Chen')

    assert_raises(HTM::EntityError) { short.unmerge! }
  end

  def test_family_ids_for_no_ids_is_empty
    assert_empty HTM::Models::Entity.family_ids_for([])
  end

  # mentions

  def test_node_entity_link_is_idempotent_on_its_key
    alice = entity('Alice Chen')
    memory = node('Alice Chen moved to Berlin')

    first = mention(memory, alice, confidence: 0.9, start_offset: 0, end_offset: 10)
    second = mention(memory, alice, confidence: 0.1)

    assert_equal first.id, second.id
    assert_in_delta 0.9, second.confidence
    assert_raises(ArgumentError) { mention(memory, alice, bogus: 1) }
  end

  def test_nodes_and_counts_cover_the_family
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    early = node('Alice Chen joined', occurred_at: Time.utc(2024, 1, 5))
    late = node('A. Chen left', occurred_at: Time.utc(2025, 6, 1))
    mention(early, alice)
    mention(late, short)
    short.merge_into!(alice)

    assert_equal [early.id, late.id].sort, alice.nodes.select_map(:id).sort
    assert_equal 2, alice.mention_count
    assert_equal Time.utc(2024, 1, 5), alice.first_seen_at
    assert_equal Time.utc(2025, 6, 1), alice.last_seen_at
    assert_equal 2, alice.mentions.count
  end

  def test_a_node_mentioning_an_entity_twice_counts_once
    alice = entity('Alice Chen')
    memory = node('Alice Chen, also Dr. Chen')
    mention(memory, alice)
    mention(memory, alice, surface_text: 'Dr. Chen')

    assert_equal 1, alice.mention_count
  end

  def test_soft_deleted_nodes_drop_out_and_return_on_restore
    alice = entity('Alice Chen')
    memory = node('Alice Chen moved to Berlin')
    mention(memory, alice)

    memory.soft_delete!

    assert_equal 0, alice.mention_count
    assert_nil alice.first_seen_at
    assert_empty HTM::Models::Node.mentioning(alice).all
    assert_empty HTM::Models::Entity.most_mentioned(limit: 1000).map(&:id) & [alice.id]

    HTM::Models::Node.with_deleted.first(id: memory.id).restore!

    assert_equal 1, alice.mention_count
    assert_equal [memory.id], HTM::Models::Node.mentioning(alice.id).select_map(:id)
  end

  def test_an_entity_with_no_mentions_has_no_dates
    alice = entity('Alice Chen')

    assert_equal 0, alice.mention_count
    assert_nil alice.last_seen_at
  end

  def test_mentioning_accepts_entities_ids_and_lists
    alice = entity('Alice Chen')
    globex = entity('Globex', type: 'organization')
    first = node('Alice Chen')
    second = node('Globex')
    mention(first, alice)
    mention(second, globex)

    found = HTM::Models::Node.mentioning([alice, globex.id]).select_map(:id)

    assert_equal [first.id, second.id].sort, found.sort
    assert_empty HTM::Models::Node.mentioning([]).all
  end

  def test_node_entities_are_canonical_and_distinct
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    globex = entity('Globex', type: 'organization')
    memory = node('Alice Chen (A. Chen) joined Globex')
    [alice, short, globex].each { mention(memory, it) }
    short.merge_into!(alice)

    assert_equal [alice.id, globex.id], memory.entities.map(&:id)
  end

  def test_hard_deleting_a_node_removes_its_mentions
    alice = entity('Alice Chen')
    memory = node('Alice Chen')
    mention(memory, alice)

    memory.delete

    assert_equal 0, HTM::Models::NodeEntity.where(entity_id: alice.id).count
  end

  # listings

  def test_most_mentioned_carries_family_statistics
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    mention(node('Alice Chen joined', occurred_at: Time.utc(2024, 1, 5)), alice)
    mention(node('A. Chen left', occurred_at: Time.utc(2025, 6, 1)), short)
    short.merge_into!(alice)

    listed = HTM::Models::Entity.most_mentioned(type: :person, limit: 1000).select { it.name.include?(@marker) }

    assert_equal [alice.id], listed.map(&:id)
    assert_equal 2, listed.first.mention_count
    assert_equal Time.utc(2024, 1, 5), listed.first.first_seen_at
    assert_equal Time.utc(2025, 6, 1), listed.first.last_seen_at
  end

  def test_most_mentioned_filters_by_type
    mention(node('Alice Chen'), entity('Alice Chen'))

    listed = HTM::Models::Entity.most_mentioned(type: %i[organization location], limit: 1000)

    assert_empty(listed.select { it.name.include?(@marker) })
  end

  def test_names_by_type_lists_canonical_names_newest_first
    mention(node('Alice Chen spoke'), entity('Alice Chen'))
    merged = entity('A. Chen')
    mention(node('A. Chen wrote'), merged)
    merged.merge_into!(entity('Bob Ruiz'))

    names = HTM::Models::Entity.names_by_type(%w[person nonesuch], limit: 1000)

    assert_equal ['person'], names.keys
    assert_equal([named('Bob Ruiz'), named('Alice Chen')], names['person'].select { it.include?(@marker) })
  end

  def test_names_by_type_leaves_out_entities_no_active_node_mentions
    entity('Never Mentioned')
    forgotten = entity('Forgotten One')
    memory = node('Forgotten One was here')
    mention(memory, forgotten)
    memory.soft_delete!
    known = entity('Alice Chen')
    mention(node('Alice Chen spoke'), known)

    names = HTM::Models::Entity.names_by_type(%w[person], limit: 1000).fetch('person').select { it.include?(@marker) }

    assert_equal [known.name], names
    assert_equal [known.id], HTM::Models::Entity.mentioned.where(Sequel.like(:name, "%#{@marker}")).select_map(:id)
  end

  def test_most_mentioned_refuses_a_malformed_type
    error = assert_raises(HTM::ValidationError) { HTM::Models::Entity.most_mentioned(type: "person'; --") }

    assert_match(/entity_type must be letters, digits and underscores/, error.message)
    assert_kind_of Array, HTM::Models::Entity.most_mentioned(type: 'person, organization', limit: 1)
  end

  def test_search_finds_similar_names_and_aliases
    alice = entity('Alice Chen')
    globex = entity('Globex', type: 'organization')
    globex.add_alias(named('Alyce Chenn'))
    entity('Berlin', type: 'location')

    found = HTM::Models::Entity.search(named('Alice Chenn'), min_similarity: 0.5).select_map(:id)

    assert_equal [alice.id, globex.id], found
  end
end
