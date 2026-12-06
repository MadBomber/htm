# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'htm/admin'
require 'json'
require 'stringio'
require 'tmpdir'

# The parts of `htm entities graph` that need no database
class EntityGraphShapeTest < Minitest::Test
  Graph = HTM::Admin::EntityGraph
  Shape = Graph::Shape

  ALICE  = { id: 1, name: 'Alice Chen', type: 'person', aliases: ['Dr. Chen'] }.freeze
  GLOBEX = { id: 2, name: 'Globex', type: 'organization', aliases: [] }.freeze

  def test_for_picks_the_graph
    assert_instance_of Graph::Focus, Graph.for('Globex', type: 'organization')
    assert_instance_of Graph::Overview, Graph.for(type: 'person', limit: 5)
  end

  def test_titles_and_empty_messages
    assert_equal 'HTM entity graph: Globex', Graph.for('Globex').default_title
    assert_equal 'HTM entity graph', Graph.for.default_title
    assert_equal 'No active memory mentions Globex.', Graph.for('Globex').nothing_to_draw
    assert_equal 'No memory mentions an entity yet.', Graph.for.nothing_to_draw
    assert_equal "No memory mentions an entity of type 'event'.", Graph.for(type: 'event').nothing_to_draw
  end

  def test_with_aliases
    mentions = { 5 => [{ id: 1, name: 'Alice Chen', type: 'person' }, { id: 2, name: 'Globex', type: 'organization' }] }

    assert_equal({ 5 => [ALICE, GLOBEX] }, Shape.with_aliases(mentions, { 1 => ['Dr. Chen'] }))
  end

  def test_radius_grows_with_the_share_of_mentions
    assert_in_delta 14.0, Shape.radius(8, 8)
    assert_in_delta 10.0, Shape.radius(2, 8)
    assert_operator Shape.radius(1, 8), :>, 6.0
  end

  def test_entity_vertex
    vertex = Shape.entity_vertex(ALICE, 1, 9.5)

    assert_equal({ id: 'e1', h: 'Alice Chen', k: 'person · in 1 memory', c: 'Alice Chen is mentioned in 1 memory.',
                   p: false, s: nil, b: 'person', t: ['Dr. Chen'], tl: 'Also known as', r: 9.5 }, vertex)
    assert_equal 'A researcher', Shape.entity_vertex(ALICE.merge(description: 'A researcher'), 3, 9.5)[:c]
  end

  def test_overlaps_are_jaccard
    assert_equal [['e1', 'e2', 0.5]], Shape.overlaps([[1, 2, 2]], { 1 => 3, 2 => 3 })
  end

  def test_figures_leave_out_zeros
    assert_equal [[2, 'entities'], [1, 'links']], Shape.figures([1, 2], [], [1])
  end

  def test_focus_lede_counts_in_words
    assert_equal 'Globex (organization): the 1 latest memory mentioning it and the 1 other entity they mention.',
                 Shape.focus_lede({ name: 'Globex', type: 'organization' }, 1, 1)
    assert_includes Shape.focus_lede({ name: 'Globex', type: 'organization' }, 3, 2), '3 latest memories mentioning it and the 2 other entities'
  end

  def test_focus_links_each_memory_to_the_entities_it_mentions
    data = Shape.focus(focus_rows)

    assert_equal [[10, 'e1', 1.0], [10, 'e2', 1.0], [11, 'e2', 1.0]], data[:edges]
    assert_equal %w[memory organization person], data[:branches].sort
    assert_equal(%w[7], data[:sources].map { it[:id] })

    by_id = data[:nodes].to_h { [it[:id], it] }
    assert_equal 'organization · in 2 memories', by_id['e2'][:k]
    assert_operator by_id['e2'][:r], :>, by_id['e1'][:r]
    assert_equal({ id: 10, k: 'Memory · 2026-01-05', c: 'Alice joined Globex', p: false, s: '7', b: 'memory',
                   t: ['Alice Chen', 'Globex'], tl: 'Mentions' }, by_id[10])
    assert_equal 'Proposition', by_id[11][:k]
    assert by_id[11][:p]
  end

  def test_focus_tells_the_page_how_to_look
    meta = Shape.focus(focus_rows)[:meta]

    assert_equal 'dark', meta[:theme]
    assert_equal false, meta[:slider]
    assert_equal 'Entity type', meta[:labels][:group]
    assert_equal [[2, 'entities'], [2, 'memories'], [3, 'links']], meta[:figs]
    assert_match(/\AGlobex \(organization\): the 2 latest memories/, meta[:lede])
    assert_match(/\AEach link is one memory mentioning one entity\..*htm entities graph\.\z/, meta[:note])
  end

  def test_overview_links_entities_by_shared_memories
    rows = { entities: [ALICE.merge(mention_count: 2), GLOBEX.merge(mention_count: 4)], pairs: [[1, 2, 2]] }
    data = Shape.overview(rows)

    assert_equal [['e1', 'e2', 0.5]], data[:edges]
    assert_equal(%w[e1 e2], data[:nodes].map { it[:id] })
    assert_empty data[:sources]
    assert_equal({ min: 0, value: 0 }, data[:meta][:slider])
    assert_equal 'The 2 most mentioned entities, linked when one memory mentions both.', data[:meta][:lede]
    assert_includes data[:meta][:note], 'Jaccard'
  end

  def test_written_summary_counts_entities_apart_from_memories
    data = { nodes: [{ id: 'e1' }, { id: 'e2' }, { id: 10 }], edges: [1, 2], sources: [] }

    assert_equal ['Entity graph written to: g.html', 'Entities: 2, memories: 1, links: 2, sources: 0'],
                 Shape.written_summary('g.html', data)
  end

  def test_the_page_renders_with_the_tag_graph_template
    html = HTM::Admin::TagGraph.render(Shape.focus(focus_rows), title: 'HTM entity graph: Globex', database: 'htm_test', d3_js: 'var d3={};')

    refute_match(/\{\{[A-Z0-9]+\}\}/, html)
    embedded = JSON.parse(html[%r{<script type="application/json" id="graph-data">(.*?)</script>}m, 1])

    assert_equal 'dark', embedded['meta']['theme']
    assert_equal 'Alice Chen', embedded['nodes'].first['h']
  end

  private

  def focus_rows
    {
      entity: { id: 2, name: 'Globex', type: 'organization' },
      nodes: [
        { id: 10, content: 'Alice joined Globex', epistemic_status: 'asserted', source_id: 7, occurred_at: Time.new(2026, 1, 5) },
        { id: 11, content: 'Globex signed', epistemic_status: 'extracted', source_id: nil, occurred_at: nil }
      ],
      mentions: { 10 => [ALICE, GLOBEX], 11 => [GLOBEX] },
      parents: { 10 => { source_id: 7, parent: nil }, 11 => { source_id: nil, parent: nil } },
      sources: [{ id: 7, file_path: '/x/notes.md', frontmatter: {} }]
    }
  end
end

# `htm entities graph` against the test database
class EntityGraphDatabaseTest < Minitest::Test
  include EntityTestSupport

  Graph = HTM::Admin::EntityGraph

  def setup
    super
    return unless @marker

    @alice = entity('Alice Chen')
    @globex = entity('Globex', type: 'organization')
    @berlin = entity('Berlin', type: 'location')
    @first = node('Alice joined Globex')
    @second = node('Globex opened in Berlin')
    [[@first, @alice], [@first, @globex], [@second, @globex], [@second, @berlin]].each { |memory, named| mention(memory, named) }
  end

  def test_focus_rows_read_the_entity_its_memories_and_their_entities
    rows = Graph.for(named('Globex')).rows

    assert_equal({ id: @globex.id, name: named('Globex'), type: 'organization' }, rows[:entity])
    assert_equal [@first.id, @second.id].sort, rows[:nodes].map { it[:id] }.sort
    assert_equal [named('Alice Chen'), named('Globex')], rows[:mentions][@first.id].map { it[:name] }.sort
    assert(rows[:mentions].values.flatten.all? { it.key?(:aliases) })
  end

  def test_focus_limit_keeps_the_latest_memories
    assert_equal 1, Graph.for(named('Globex'), limit: 1).rows[:nodes].size
  end

  def test_overview_rows_pair_the_entities_mentioned_together
    ids = [@alice.id, @globex.id, @berlin.id]
    pairs = HTM.db.fetch(Graph::Overview::PAIRS_SQL, ids:).map { it.values_at(:source, :target, :shared) }

    assert_equal [[@alice.id, @globex.id, 1], [@globex.id, @berlin.id, 1]].map { |a, b, n| [*[a, b].sort, n] }.sort, pairs.sort
  end

  def test_overview_rows_of_a_type
    rows = Graph.for(type: 'location', limit: 500).rows

    assert_includes rows[:entities].map { it[:id] }, @berlin.id
    assert(rows[:entities].all? { it[:type] == 'location' })
  end

  def test_write_writes_one_self_contained_page
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'globex.html')
      out = StringIO.new

      assert_equal path, Graph.for(named('Globex')).write(path:, d3_js: 'var d3={};', out:)

      html = File.read(path)
      assert_includes html, "<title>HTM entity graph: #{named('Globex')}</title>"
      assert_includes html, '<script>var d3={};</script>'
      assert_includes out.string, "Entity graph written to: #{path}"
      assert_includes out.string, 'Entities: 3, memories: 2, links: 4, sources: 0'
    end
  end

  def test_write_reports_a_path_it_cannot_write
    error = assert_raises(HTM::Admin::Error) do
      Graph.for(named('Globex')).write(path: '/nonexistent-dir/x.html', d3_js: nil, out: StringIO.new)
    end

    assert_equal 'Error: cannot write /nonexistent-dir/x.html: No such file or directory', error.message
  end

  def test_write_reports_an_entity_no_memory_mentions
    lonely = entity('Initech', type: 'organization')
    out = StringIO.new

    assert_nil Graph.for(lonely.name).write(path: '/nonexistent/never.html', out:)
    assert_equal "No active memory mentions #{lonely.name}.\n", out.string
  end

  def test_write_raises_for_an_unknown_entity
    assert_raises(HTM::NotFoundError) { Graph.for(named('Nobody')).write(path: '/nonexistent/never.html', out: StringIO.new) }
  end
end
