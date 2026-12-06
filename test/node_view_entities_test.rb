# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'json'
require 'htm/node_view'

# HTM::NodeView: nodes carry their entities, and the entity views are
# JSON-ready
class NodeViewEntitiesTest < Minitest::Test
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

  def setup
    super
    @htm = HTM.new(robot_name: "node-view-#{@marker}")
    @alice  = named('Alice Chen')
    @globex = named('Globex')
    @first  = remember("#{@alice} joined Globex", occurred_at: '2024-02-01',
                                                 entities: [{ name: @alice, type: :person }, { name: @globex, type: :organization }])
    @second = remember("#{@alice} left", occurred_at: '2025-02-01', entities: [{ name: @alice, type: :person }])
    @plain  = remember('Nobody was named')
  end

  def teardown
    HTM::Models::Robot.where(name: "node-view-#{@marker}").delete if database_available? && @marker
    super
  end

  def test_node_summary_and_detail_carry_the_entities
    both = [{ id: @htm.entity(@alice)[:id], name: @alice, type: 'person' },
            { id: @htm.entity(@globex)[:id], name: @globex, type: 'organization' }]

    assert_equal both, HTM::NodeView.node_summary(HTM::NodeView.find_node!(@first))[:entities]
    assert_equal both, HTM::NodeView.node_detail(HTM::NodeView.find_node!(@first))[:entities]
    assert_empty HTM::NodeView.node_summary(HTM::NodeView.find_node!(@plain))[:entities]
  end

  def test_nodes_with_tags_keeps_the_order_and_skips_missing_nodes
    assert_equal [@second, @first], HTM::NodeView.nodes_with_tags([@second, 0, @first]).map(&:id)
    assert_empty HTM::NodeView.nodes_with_tags([])
  end

  def test_entity_brief
    record = HTM::EntityLookup.find!(@alice)

    assert_equal({ id: record.id, name: @alice, type: 'person' }, HTM::NodeView.entity_brief(record))
  end

  def test_entity_type_accepts_configured_and_stored_types_and_lists_them_otherwise
    stored = "kind#{@marker.downcase}"
    @htm.add_entity(@plain, named('Custom'), type: :person)
    HTM::Models::Entity.named(named('Custom')).update(entity_type: stored)

    assert_nil HTM::NodeView.entity_type!(nil)
    assert_equal 'Person', HTM::NodeView.entity_type!('Person')
    assert_equal stored, HTM::NodeView.entity_type!(stored)
    assert_equal 'person,organization', HTM::NodeView.entity_type!('person,organization')
    assert_includes HTM::NodeView.known_entity_types, stored
    error = assert_raises(HTM::EntityError) { HTM::NodeView.entity_type!('person,bogus') }
    assert_match(/\Aunknown entity type "bogus"; the known types are person, organization, .*#{stored}/, error.message)
  end

  def test_configured_entity_type_refuses_a_type_that_is_only_stored
    assert_equal :person, HTM::NodeView.configured_entity_type!(:person)
    error = assert_raises(HTM::EntityError) { HTM::NodeView.configured_entity_type!('starship') }
    assert_equal "unknown entity type \"starship\"; the configured types are #{HTM.config.entity_types.join(', ')} " \
                 '(entity.types and entity.custom_types)', error.message
    assert_raises(HTM::EntityError) { HTM::NodeView.configured_entity_type!(' ') }
  end

  def test_entities_are_canonical_whatever_name_the_node_uses
    @htm.merge_entities(@globex, into: named('Globex Corporation').tap { @htm.add_entity(@plain, it, type: :organization) })

    assert_equal([@alice, named('Globex Corporation')], HTM::NodeView.entities_of(@first).map { it[:name] })
  end

  def test_node_summaries_read_the_entities_of_a_list_in_one_query
    nodes = HTM::Models::Node.where(id: [@first, @second, @plain]).eager(:tags).order(:id).all
    summaries = nil

    assert_equal(1, queries { summaries = HTM::NodeView.node_summaries(nodes, content_limit: 10) })
    assert_equal([2, 1, 0], summaries.map { it[:entities].size })
    assert_equal 11, summaries.first[:content].length
  end

  def test_recall_entries_carry_the_entities
    rows = @htm.recall("#{@alice} #{@marker}", raw: true, **HTM::NodeView.recall_options(limit: 10, strategy: 'fulltext', entity: @globex))

    entries = HTM::NodeView.recall_entries(rows)

    assert_equal([@first], entries.map { it[:id] })
    assert_equal([{ name: @alice, type: 'person' }, { name: @globex, type: 'organization' }],
                 entries.first[:entities].map { it.slice(:name, :type) })
    assert_equal([@htm.entity(@alice)[:id], @htm.entity(@globex)[:id]], entries.first[:entities].map { it[:id] })
  end

  def test_recall_options_pass_entity_filters_and_drop_blank_ones
    options = HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid', entity: '', entities: [], entity_match: 'all',
                                           entity_type: 'person')

    assert_equal({ entity_match: 'all', entity_type: 'person' }, options.slice(*HTM::SearchFilters::ENTITY_OPTIONS))
    assert_empty HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid').slice(*HTM::SearchFilters::ENTITY_OPTIONS)
  end

  def test_working_memory_and_deleted_entries_carry_the_entities
    robot = HTM::Models::Robot.first(name: "node-view-#{@marker}")
    in_memory = HTM::NodeView.working_memory_entries(robot).to_h { [it[:id], it[:entities].map { |entity| entity[:name] }] }
    @htm.forget(@second)
    deleted = HTM::NodeView.deleted_entries(limit: 500).find { it[:id] == @second }

    assert_equal({ @first => [@alice, @globex], @second => [@alice], @plain => [] }, in_memory)
    assert_equal [{ id: @htm.entity(@alice)[:id], name: @alice, type: 'person' }], deleted[:entities]
    refute_nil deleted[:deleted_at]
  end

  def test_entity_views_are_json_ready
    view = HTM::NodeView.entity_view(@htm.entity(@alice))
    list = HTM::NodeView.entities_view(@htm.entities(limit: 500)).select { it[:name].include?(@marker) }

    assert_equal %i[id name type description aliases mention_count first_seen_at last_seen_at], view.keys
    assert_equal [@alice, 'person', 2], view.values_at(:name, :type, :mention_count)
    assert_equal [HTM::Models::Node[@first].occurred_at.iso8601, HTM::Models::Node[@second].occurred_at.iso8601],
                 view.values_at(:first_seen_at, :last_seen_at)
    assert_equal [view, HTM::NodeView.entity_view(@htm.entity(@globex))], list
    assert_equal view.transform_keys(&:to_s), JSON.parse(JSON.generate(view))
  end

  def test_related_entities_view
    assert_equal [{ id: @htm.entity(@globex)[:id], name: @globex, type: 'organization', weight: 1 }],
                 HTM::NodeView.related_entities_view(@htm.related_entities(@alice))
  end

  def test_entity_report_view_is_json_ready
    view = HTM::NodeView.entity_report_view(@htm.entity_report(@alice))

    assert_equal %i[entity counts related nodes], view.keys
    assert_equal({ nodes: 2, deleted_nodes: 0, mentions: 2 }, view[:counts])
    assert_equal([@globex], view[:related].map { it[:name] })
    assert_equal([@first, @second], view[:nodes].map { it[:id] })
    assert_equal HTM::Models::Node[@first].occurred_at.iso8601, view[:nodes].first[:occurred_at]
    assert_equal view[:nodes].first.keys.map(&:to_s), JSON.parse(JSON.generate(view))['nodes'].first.keys
    assert(view[:nodes].all? { it[:created_at].is_a?(String) })
  end

  def test_first_mention_view_keeps_the_entity
    view = HTM::NodeView.first_mention_view(@htm.first_mention(@alice))

    assert_equal({ name: @alice, type: 'person' }, view[:entity].slice(:name, :type))
    assert_equal HTM::Models::Node[@first].occurred_at.iso8601, view[:earliest_known]
  end

  private

  def remember(text, **) = @htm.remember("#{text} #{@marker}", **)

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
