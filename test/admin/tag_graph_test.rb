# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'json'
require 'securerandom'
require 'stringio'
require 'tmpdir'

# The parts of `asgard tags graph` that need no database.
class TagGraphTest < Minitest::Test
  Graph = HTM::Admin::TagGraph

  def test_branch_of_takes_the_level_below_the_prefix_most_tags_pass_through
    tags = %w[medicine medicine:cardiology medicine:genetics medicine:genetics:gata1 medicine:genetics:trisomy-21]

    assert_equal 'genetics', Graph.branch_of(tags, 'medicine')
  end

  def test_branch_of_without_a_prefix_uses_the_root_level
    assert_equal 'ai', Graph.branch_of(%w[ai ai:llm database], nil)
  end

  def test_branch_of_breaks_ties_by_name
    assert_equal 'anatomy', Graph.branch_of(%w[medicine:genetics medicine:anatomy], 'medicine')
  end

  def test_branch_of_ignores_tags_that_only_share_the_prefix_text
    assert_equal 'general', Graph.branch_of(%w[medicine medicines:herbal], 'medicine')
  end

  def test_branch_of_nested_prefix
    assert_equal 'gata1', Graph.branch_of(%w[medicine:genetics:gata1:variant], 'medicine:genetics')
  end

  def test_source_of_follows_propositions_to_their_file
    parents = { 3 => { source_id: nil, parent: 2 }, 2 => { source_id: 7, parent: nil } }

    assert_equal 7, Graph.source_of(3, parents)
    assert_nil Graph.source_of(99, parents)
  end

  def test_source_of_stops_on_a_cycle
    parents = { 1 => { source_id: nil, parent: 2 }, 2 => { source_id: nil, parent: 1 } }

    assert_nil Graph.source_of(1, parents)
  end

  def test_parent_id_reads_string_or_symbol_keys
    assert_equal 5, Graph.parent_id({ 'source_node_id' => '5' })
    assert_equal 6, Graph.parent_id({ source_node_id: 6 })
    assert_nil Graph.parent_id(nil)
  end

  def test_source_info_from_frontmatter
    row = { id: 4, file_path: '/x/pmid_1.md',
            frontmatter: { 'title' => 'A study.', 'url' => 'https://example.org/1', 'journal' => 'Nature', 'year' => '2025' } }

    assert_equal({ id: '4', title: 'A study', url: 'https://example.org/1', detail: 'Nature 2025' }, Graph.source_info(row))
  end

  def test_source_info_falls_back_to_file_name_and_doi
    row = { id: 9, file_path: '/x/notes.md', frontmatter: { 'doi' => '10.1/abc' } }

    assert_equal({ id: '9', title: 'notes.md', url: 'https://doi.org/10.1/abc', detail: '' }, Graph.source_info(row))
  end

  def test_lineage_and_missing_parents
    rows = [{ id: 3, metadata: { 'source_node_id' => 2 }, source_id: nil }, { id: 5, metadata: {}, source_id: 9 }]
    known = Graph.lineage(rows)

    assert_equal({ 3 => { source_id: nil, parent: 2 }, 5 => { source_id: 9, parent: nil } }, known)
    assert_equal [2], Graph.missing_parents(known.values, known)
    assert_empty Graph.missing_parents(known.values, known.merge(2 => { source_id: 7, parent: nil }))
  end

  def test_graph_node_takes_its_source_through_its_parent
    rows = sample_rows
    node = Graph.graph_node(rows[:nodes][2], rows, rows[:sources].to_h { [it[:id], it] }, 'med')

    assert_equal({ id: 3, c: 'fact', p: true, s: '7', b: 'genetics', t: %w[med med:genetics:gata1] }, node)
  end

  def test_written_summary
    data = { nodes: [1, 2], edges: [1], sources: [] }

    assert_equal ["Tag graph written to: g.html", "Nodes: 2, links: 1, sources: 0"], Graph.written_summary('g.html', data)
  end

  def test_build_shapes_nodes_branches_sources_and_edges
    data = Graph.build(sample_rows, prefix: 'med')

    assert_equal({ prefix: 'med' }, data[:meta])
    assert_equal %w[genetics cardiology], data[:branches]
    assert_equal(%w[7], data[:sources].map { it[:id] })
    assert_equal [[1, 2, 0.333], [2, 3, 0.5]], data[:edges]

    by_id = data[:nodes].to_h { [it[:id], it] }
    assert_equal '7', by_id[3][:s], 'a proposition takes its parent node\'s file'
    assert by_id[3][:p]
    assert_nil by_id[1][:s]
    assert_equal 'general', by_id[4][:b]
    assert_equal 'x' * Graph::CONTENT_CHARS, by_id[1][:c]
  end

  def test_render_embeds_data_safely_and_escapes_the_title
    data = { meta: { prefix: nil }, branches: [], sources: [], nodes: [{ id: 1, c: '</script><b>x', t: [] }], edges: [] }
    html = Graph.render(data, title: 'A <b> & B', database: 'htm_test', d3_js: 'var d3={};</script>')

    assert_includes html, '<title>A &lt;b&gt; &amp; B</title>'
    assert_includes html, '<\/script><b>x'
    refute_includes html, '</script><b>x'
    assert_includes html, '<script>var d3={};<\/script></script>'
    refute_match(/\{\{[A-Z0-9]+\}\}/, html)

    embedded = html[%r{<script type="application/json" id="graph-data">(.*?)</script>}m, 1]
    assert_equal '</script><b>x', JSON.parse(embedded)['nodes'][0]['c']
  end

  def test_render_accepts_a_binary_d3_download_beside_utf8_content
    data = { meta: {}, branches: [], sources: [], nodes: [{ id: 1, c: 'Ödem – café', t: [] }], edges: [] }
    html = Graph.render(data, title: 'Ü', database: 'd', d3_js: (+'var d3 = "µ";').force_encoding(Encoding::BINARY))

    assert_equal Encoding::UTF_8, html.encoding
    assert_includes html, 'var d3 = "µ";'
  end

  def test_render_links_the_cdn_without_an_embedded_d3
    html = Graph.render({ meta: {}, branches: [], sources: [], nodes: [], edges: [] }, title: 't', database: 'd')

    assert_includes html, %(<script src="#{Graph::D3_URL}"></script>)
  end

  private

  def sample_rows
    {
      nodes: [
        { id: 1, content: 'x' * 900, metadata: {}, source_id: nil },
        { id: 2, content: 'chunk', metadata: {}, source_id: 7 },
        { id: 3, content: 'fact', metadata: { 'is_proposition' => true, 'source_node_id' => 2 }, source_id: nil },
        { id: 4, content: 'bare', metadata: {}, source_id: nil }
      ],
      tags: {
        1 => %w[med med:cardiology], 2 => %w[med med:genetics], 3 => %w[med med:genetics:gata1], 4 => %w[med]
      },
      edges: [[1, 2, 0.3333], [2, 3, BigDecimal('0.5')]],
      parents: {
        1 => { source_id: nil, parent: nil }, 2 => { source_id: 7, parent: nil },
        3 => { source_id: nil, parent: 2 }, 4 => { source_id: nil, parent: nil }
      },
      sources: [{ id: 7, file_path: '/x/a.md', frontmatter: {} }, { id: 8, file_path: '/x/unused.md', frontmatter: {} }]
    }
  end
end

# `asgard tags graph` against the test database.
class TagGraphDatabaseTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @prefix = "tg#{SecureRandom.hex(4)}"
    @nodes = 2.times.map do |i|
      content = "tag graph test #{i} #{SecureRandom.hex(8)}"
      node = HTM::Models::Node.create(content:, content_hash: Digest::SHA256.hexdigest(content))
      ["#{@prefix}:alpha", @prefix].each { |name| link_tag(node, name) }
      node
    end
    HTM.db[:node_relationships].insert(source_id: @nodes[0].id, target_id: @nodes[1].id, rel_type: 'related_to',
                                       weight: 1.0, origin: 'tag_cooccurrence', created_at: Time.now, updated_at: Time.now)
  end

  def teardown
    return unless database_available?

    ids = @nodes&.map(&:id) || []
    HTM.db[:node_relationships].where(source_id: ids).delete
    HTM.db[:node_tags].where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    HTM.db[:tags].where(Sequel.like(:name, "#{@prefix}%")).delete
  end

  def test_write_produces_a_page_with_the_prefix_nodes_and_their_link
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'graph.html')
      out = StringIO.new
      HTM::Admin::TagGraph.write(@prefix, path:, d3_js: nil, out:)

      data = JSON.parse(File.read(path)[%r{<script type="application/json" id="graph-data">(.*?)</script>}m, 1])
      assert_equal(@nodes.map(&:id).sort, data['nodes'].map { it['id'] }.sort)
      assert_equal [[@nodes[0].id, @nodes[1].id, 1.0]], data['edges']
      assert_equal %w[alpha], data['branches']
      assert_includes out.string, 'Nodes: 2, links: 1'
    end
  end

  def test_write_reports_an_unknown_prefix
    out = StringIO.new

    assert_nil HTM::Admin::TagGraph.write("#{@prefix}-none", path: '/nonexistent/x.html', d3_js: nil, out:)
    assert_includes out.string, 'No nodes tagged under'
  end

  private

  def link_tag(node, name)
    tag = HTM::Models::Tag.find_or_create(name:)
    HTM.db[:node_tags].insert(node_id: node.id, tag_id: tag.id, created_at: Time.now)
  end
end
