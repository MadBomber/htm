# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'minitest/mock'

# HTM::Robots::Actions.merge_nodes and the entity mentions of the merged nodes
class RobotsMergeMentionsTest < Minitest::Test
  include EntityTestSupport

  ACTIONS = HTM::Robots::Actions

  def test_the_kept_node_takes_the_dropped_nodes_mentions_it_names
    globex = entity('Globex', type: 'organization')
    acme = entity('Acme', type: 'organization')
    keep = node('Yesterday Globex signed')
    drop = node('Globex signed with Acme')
    mention(drop, globex, surface_text: 'Globex', start_offset: 0, end_offset: 6, confidence: 0.75, role: 'signer')
    mention(drop, acme, surface_text: 'Acme')

    ACTIONS.merge_nodes(keep_id: keep.id, drop_ids: [drop.id])

    carried = HTM::Models::NodeEntity.for_node(keep.id).all
    assert_equal [globex.id], carried.map(&:entity_id)
    assert_equal ['Globex', 10, 16, 'signer'], carried.first.values.values_at(:surface_text, :start_offset, :end_offset, :role)
    assert_in_delta 0.75, carried.first.confidence
  end

  def test_carrying_a_mention_the_kept_node_has_changes_nothing
    globex = entity('Globex', type: 'organization')
    keep = node('Globex signed')
    drop = node('Globex signed again')
    mention(keep, globex, surface_text: 'Globex', confidence: 0.5)
    mention(drop, globex, surface_text: 'Globex', confidence: 0.9)

    ACTIONS.merge_nodes(keep_id: keep.id, drop_ids: [drop.id])

    assert_equal [0.5], HTM::Models::NodeEntity.for_node(keep.id).select_map(:confidence)
  end

  def test_a_rewrite_drops_the_mentions_and_extracts_again_when_extraction_is_on
    HTM.configure { |config| config.entity.enabled = true }
    globex = entity('Globex', type: 'organization')
    keep = node('Globex signed')
    drop = node('Globex signed again')
    [keep, drop].each { mention(it, globex, surface_text: 'Globex') }
    enqueued = []

    HTM::JobAdapter.stub(:enqueue, ->(job, **params) { enqueued << [job, params] }) do
      ACTIONS.merge_nodes(keep_id: keep.id, drop_ids: [drop.id], content: "Globex signed twice #{@marker}")
    end

    assert_empty HTM::Models::NodeEntity.for_node(keep.id).all
    assert_includes enqueued, [HTM::Jobs::GenerateEntitiesJob, { node_id: keep.id }]
  end

  def test_a_rewrite_keeps_the_mentions_the_new_wording_names_when_extraction_is_off
    globex = entity('Globex', type: 'organization')
    acme = entity('Acme', type: 'organization')
    initech = entity('Initech', type: 'organization')
    keep = node('Acme and Globex signed')
    drop = node('Initech signed too')
    mention(keep, acme, surface_text: 'Acme', start_offset: 0, end_offset: 4)
    mention(keep, globex, surface_text: 'Globex', start_offset: 9, end_offset: 15)
    mention(drop, initech, surface_text: 'Initech')
    enqueued = []

    HTM::JobAdapter.stub(:enqueue, ->(job, **) { enqueued << job }) do
      ACTIONS.merge_nodes(keep_id: keep.id, drop_ids: [drop.id], content: "Both Globex and Initech signed #{@marker}")
    end

    kept = HTM::Models::NodeEntity.for_node(keep.id).order(:start_offset).all
    assert_equal([['Globex', 5, 11], ['Initech', 16, 23]], kept.map { it.values.values_at(:surface_text, :start_offset, :end_offset) })
    refute_includes enqueued, HTM::Jobs::GenerateEntitiesJob
  end

  def test_refit_drops_the_mentions_a_content_no_longer_names
    globex = entity('Globex', type: 'organization')
    acme = entity('Acme', type: 'organization')
    memory = node('Now only Acme is named')
    mention(memory, globex, surface_text: 'Globex', start_offset: 0, end_offset: 6)
    mention(memory, acme, surface_text: 'Acme', start_offset: 0, end_offset: 4)

    HTM::Models::NodeEntity.refit(memory)

    assert_equal([['Acme', 9, 13]], HTM::Models::NodeEntity.for_node(memory.id).all.map { it.values.values_at(:surface_text, :start_offset, :end_offset) })
  end
end
