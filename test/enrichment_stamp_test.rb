# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::EnrichmentStamp: the mark an enrichment step leaves on a node it has examined
class EnrichmentStampTest < Minitest::Test
  include EntityTestSupport

  Stamp = HTM::EnrichmentStamp

  def test_mark_writes_the_time_under_the_kind
    memory = node('Stamped')

    assert_equal 1, Stamp.mark(memory.id, :propositions, now: Time.utc(2026, 3, 4, 5, 6, 7))
    assert_equal({ 'propositions' => '2026-03-04T05:06:07.000000Z' }, memory.refresh.metadata['enrichment'])
  end

  def test_mark_records_the_domain_of_a_step_that_depends_on_it
    memory = node('Stamped')
    Stamp.mark(memory.id, :entities, now: Time.utc(2026, 3, 4, 5, 6, 7))

    assert_equal({ 'entities' => { 'at' => '2026-03-04T05:06:07.000000Z', 'domain' => ['general'] } }, memory.refresh.metadata['enrichment'])
    assert_nil Stamp.domain_details(:embedding)
  end

  def test_under_other_domain_tells_the_nodes_examined_with_other_profiles
    old, other, current, bare = Array.new(4) { node("Examined #{it}") }.map(&:id)
    Stamp.mark(old, :tags, details: { 'by' => 'an earlier version' })
    Stamp.mark(other, :tags, details: { 'domain' => ['biomedical'] })
    Stamp.mark(current, :tags)
    mine = HTM::Models::Node.where(id: [old, other, current, bare])

    assert_equal [other], mine.where(Stamp.under_other_domain(:tags)).select_map(:id)
    HTM.config.domain.namespaces = { 'default' => ['biomedical'] }
    assert_equal [old, current], mine.where(Stamp.under_other_domain(:tags)).select_order_map(:id)
  end

  def test_mark_keeps_the_other_metadata_and_the_other_stamps
    memory = node('Stamped', metadata: Sequel.pg_jsonb('source' => 'user'))
    Stamp.mark(memory.id, :tags, now: Time.utc(2026, 1, 1))

    Stamp.mark(memory.id, :entities, now: Time.utc(2026, 1, 2))

    metadata = memory.refresh.metadata.to_h
    assert_equal 'user', metadata['source']
    assert_equal %w[entities tags], metadata['enrichment'].keys.sort
  end

  def test_mark_replaces_an_earlier_stamp
    memory = node('Stamped')
    Stamp.mark(memory.id, :entities, now: Time.utc(2026, 1, 1))

    Stamp.mark(memory.id, :entities, now: Time.utc(2026, 1, 2))

    assert_equal '2026-01-02T00:00:00.000000Z', memory.refresh.metadata['enrichment']['entities']['at']
  end

  def test_mark_leaves_updated_at_alone
    memory = node('Stamped')
    HTM.db[:nodes].where(id: memory.id).update(updated_at: Time.utc(2020, 1, 1))

    Stamp.mark(memory.id, :entities)

    assert_equal Time.utc(2020, 1, 1), memory.refresh.updated_at.utc
  end

  def test_clear_removes_only_that_stamp
    memory = node('Stamped', metadata: Sequel.pg_jsonb('source' => 'user'))
    Stamp.mark(memory.id, :tags)
    Stamp.mark(memory.id, :entities)

    Stamp.clear(memory.id, :entities)

    metadata = memory.refresh.metadata.to_h
    assert_equal ['tags'], metadata['enrichment'].keys
    assert_equal 'user', metadata['source']
  end

  def test_clear_of_an_unstamped_node_changes_nothing
    memory = node('Bare', metadata: Sequel.pg_jsonb('source' => 'user'))

    Stamp.clear(memory.id, :entities)

    assert_equal({ 'source' => 'user' }, memory.refresh.metadata.to_h)
  end

  def test_stamped_tells_the_examined_nodes_from_the_others
    examined = node('Examined')
    other_kind = node('Tagged only')
    bare = node('Bare')
    Stamp.mark(examined.id, :entities)
    Stamp.mark(other_kind.id, :tags)
    mine = HTM::Models::Node.where(id: [examined.id, other_kind.id, bare.id])

    assert_equal [examined.id], mine.where(Stamp.stamped(:entities)).select_map(:id)
    assert_equal [other_kind.id, bare.id].sort, mine.exclude(Stamp.stamped(:entities)).select_map(:id).sort
  end

  def test_a_stamp_does_not_hide_the_node_from_a_metadata_filter
    memory = node('Filtered', metadata: Sequel.pg_jsonb('source' => 'user'))
    Stamp.mark(memory.id, :entities)

    condition = HTM::SqlBuilder.metadata_condition({ 'source' => 'user' }, table_alias: 'nodes')

    assert_equal [memory.id], HTM::Models::Node.where(id: memory.id).where(Sequel.lit(condition)).select_map(:id)
  end
end
