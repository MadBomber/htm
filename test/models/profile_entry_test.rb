# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'

# HTM::Models::ProfileEntry: scopes, soft delete, and the trigger that keeps
# source_node_ids true when a node is permanently deleted
class ProfileEntryTest < Minitest::Test
  include EntityTestSupport


  def setup
    super
    @maria = entity('Maria Okafor')
  end

  def test_kind_is_validated
    entry = model.new(entity_id: @maria.id, kind: 'mood', content: 'Maria is cheerful')

    refute_predicate entry, :valid?
    assert entry.errors[:kind]
  end

  def test_sources_are_stored_distinct_and_sorted
    entry = write(sources: [5, 3, 5])

    assert_equal [3, 5], entry.source_ids
  end

  def test_for_entities_covers_the_family
    duplicate = entity('M. Okafor')
    own = write
    theirs = write(entity: duplicate, content: 'Maria Okafor lives in Lagos')
    duplicate.merge_into!(@maria)

    assert_equal [own.id, theirs.id], model.for_entities(@maria).order(:id).select_map(:id)
    assert_equal [theirs.id], model.for_entities(duplicate).select_map(:id)
  end

  def test_citing_finds_entries_by_source
    source = node('Maria said she is an engineer')
    cited = write(sources: [source.id])
    write(content: 'Maria Okafor lives in Lagos')

    assert_equal [cited.id], model.citing(source.id).select_map(:id)
  end

  def test_soft_delete_and_restore
    entry = write

    entry.soft_delete!

    assert_predicate entry, :deleted?
    assert_nil model[entry.id]
    assert_equal [entry.id], model.deleted.where(entity_id: @maria.id).select_map(:id)

    entry.restore!

    refute_predicate entry, :deleted?
    assert model[entry.id]
  end

  # profile_entries_node_purged

  def test_a_purged_node_leaves_the_entries_citing_it
    kept = node('Maria said she is an engineer')
    purged = node('Maria repeated she is an engineer')
    entry = write(sources: [kept.id, purged.id])

    HTM::Models::Node.dataset.unfiltered.where(id: purged.id).delete

    assert_equal [kept.id], model[entry.id].source_ids
  end

  def test_an_entry_whose_only_source_is_purged_is_deleted
    purged = node('Maria said she is an engineer')
    entry = write(sources: [purged.id])

    HTM::Models::Node.dataset.unfiltered.where(id: purged.id).delete

    assert_nil model.with_deleted[entry.id]
  end

  def test_an_entry_without_sources_is_untouched_by_a_purge
    entry = write
    purged = node('Something else entirely')

    HTM::Models::Node.dataset.unfiltered.where(id: purged.id).delete

    assert model[entry.id]
  end

  def test_an_entry_goes_with_its_entity
    entry = write

    HTM::Models::Entity.with_deleted.where(id: @maria.id).delete

    assert_nil model.with_deleted[entry.id]
  end

  private

  def model = HTM::Models::ProfileEntry

  def write(entity: @maria, content: 'Maria Okafor is a structural engineer', sources: [])
    model.create(entity_id: entity.id, kind: 'identity', content:, source_node_ids: model.source_array(sources))
  end
end
