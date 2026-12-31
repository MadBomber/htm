# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../examples/15_pubmed_graph/pubmed_graph'

# Turning an HTM database's rows into a graph page, without a database
class PubmedGraphTest < Minitest::Test
  ARTICLE = { id: 1, content: "Trisomy\n\nAn abstract.", occurred_at: Time.new(2026, 12, 3),
              metadata: { 'source' => 'pubmed', 'title' => 'Trisomy', 'pmid' => '7', 'enrichment' => {} } }.freeze

  def rows(**changes)
    {
      memories: [ARTICLE, { id: 2, content: 'A fact', metadata: {}, occurred_at: nil }],
      entities: [{ id: 1, name: 'DS', entity_type: 'disease', merged_into_id: 2 },
                 { id: 2, name: 'Down syndrome', entity_type: 'disease', merged_into_id: nil }],
      aliases: [{ entity_id: 2, alias: 'T21' }],
      tags: [{ id: 1, name: 'health:genetics' }],
      robots: [{ id: 1, name: 'Reader' }],
      links: [{ from_node_id: 2, to_node_id: 1 }],
      mentions: [{ node_id: 1, entity_id: 1 }, { node_id: 1, entity_id: 2 }],
      taggings: [{ node_id: 2, tag_id: 1 }, { node_id: 99, tag_id: 1 }],
      relationships: [relationship(1, 2, 0.8), relationship(2, 1, 0.8996), relationship(1, 2, 0.3, 'entity_cooccurrence')],
      robot_nodes: [{ robot_id: 1, node_id: 1 }]
    }.merge(changes)
  end

  def relationship(source_id, target_id, weight, origin = 'embedding_similarity') = { source_id:, target_id:, weight:, origin: }

  def graph = @graph ||= PubmedGraph.build(rows)

  def ends(layer) = graph[:layers][layer].each_slice(2).map { |pair| pair.map { graph[:points][it][:label] } }

  def test_every_kind_of_row_is_a_point_and_a_merged_entity_is_not
    kinds = graph[:points].map { it[:kind] }

    assert_equal %w[proposition tag entity article robot], kinds
  end

  def test_an_article_has_its_abstract_without_the_title
    article = PubmedGraph.article_point(ARTICLE)

    assert_equal ['Trisomy', 'An abstract.', '2026-12-03', '7'], article.values_at(:label, :text, :date, :pmid)
    refute article.key?(:enrichment)
  end

  def test_an_entity_has_its_aliases
    assert_equal %w[T21], graph[:points].find { it[:kind] == 'entity' }[:aliases]
  end

  def test_lines_join_the_points_of_their_rows
    assert_equal [['A fact', 'Trisomy']], ends(:derived)
    assert_equal [%w[Reader Trisomy]], ends(:robot)
  end

  def test_mentions_of_a_merged_entity_are_one_line_to_the_entity_it_went_into
    assert_equal [['Trisomy', 'Down syndrome']], ends(:mentions)
  end

  def test_a_line_to_a_missing_point_is_left_out
    assert_equal [['A fact', 'health:genetics']], ends(:tagged)
  end

  def test_both_directions_of_a_relationship_are_one_line_with_the_higher_weight_rounded_down
    assert_equal 1, ends(:similar).size
    assert_equal [0.899], graph[:weights]
    assert_equal 1, ends(:shared).size
  end

  def test_similar_lines_are_strongest_first
    memories = [1, 2, 3].map { { id: it, content: it.to_s, metadata: {}, occurred_at: nil } }
    built    = PubmedGraph.build(rows(memories:, relationships: [relationship(1, 2, 0.7), relationship(2, 3, 0.9)]))

    assert_equal [0.9, 0.7], built[:weights]
    assert_equal [1, 2, 0, 1], built[:layers][:similar]
  end

  def test_survivor_follows_merges_and_stops_at_a_loop
    assert_equal 3, PubmedGraph.survivor(1, { 1 => 2, 2 => 3 })
    assert_includes [1, 2], PubmedGraph.survivor(1, { 1 => 2, 2 => 1 })
  end

  def test_data_cannot_end_the_script_element
    page = PubmedGraph.page({ label: '</script>\\0' }, "<script>#{PubmedGraph::PLACEHOLDER}</script>")

    assert_equal 1, page.scan('</script>').size
    assert_equal({ 'label' => '</script>\\0' }, JSON.parse(page[%r{<script>(.*)</script>}, 1]))
  end

  def test_the_template_has_the_placeholder_once
    assert_equal 1, File.read(PubmedGraph::TEMPLATE).scan(PubmedGraph::PLACEHOLDER).size
  end
end
