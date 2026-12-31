# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../examples/15_pubmed_graph/pubmed_clusters'

# Grouping the articles of a graph by topic, without a database
class PubmedClustersTest < Minitest::Test
  # Articles 0-2 have the tag knee, 3-5 the tag eye, and all of them the
  # entity trial. Proposition 6 is from article 0.
  def graph(similar: [], weights: [])
    points = Array.new(6) { { kind: 'article', label: "Article #{it}" } } +
             [{ kind: 'proposition', label: 'A fact' }, { kind: 'tag', label: 'body:knee-pain' }, { kind: 'tag', label: 'body:eye' },
              { kind: 'entity', label: 'trial' }, { kind: 'robot', label: 'Reader' }]
    mentions = (0..5).flat_map { [it, 9] }
    { points:, weights:, layers: { derived: [6, 0], tagged: [6, 7, 1, 7, 2, 7, 3, 8, 4, 8, 5, 8], mentions:, similar: } }
  end

  def test_articles_with_the_same_tags_are_a_cluster_named_after_them
    built = PubmedClusters.build(graph)

    assert_equal [{ name: 'knee pain', articles: 3 }, { name: 'eye', articles: 3 }], built[:clusters]
    assert_equal [0, 0, 0, 1, 1, 1], built[:membership].first(6)
  end

  def test_other_points_go_with_their_articles_unless_shared_by_the_clusters
    assert_equal [0, 0, 1, -1, -1], PubmedClusters.build(graph)[:membership].last(5)
  end

  def test_no_articles_give_no_clusters
    empty = { points: [], weights: [], layers: { derived: [], tagged: [], mentions: [], similar: [] } }

    assert_equal({ clusters: [], membership: [] }, PubmedClusters.build(empty))
  end

  def test_an_article_like_no_other_is_a_cluster_named_after_its_title
    lone = { points: [{ kind: 'article', label: 'Alone' }], weights: [], layers: { derived: [], tagged: [], mentions: [], similar: [] } }

    assert_equal [{ name: 'Alone', articles: 1 }], PubmedClusters.build(lone)[:clusters]
  end

  def test_similarity_joins_the_articles_of_the_propositions
    assert_equal({ [0, 1] => 1.0 }, PubmedClusters.similarity({ 0 => 0, 6 => 0, 1 => 1 }, [6, 1, 6, 0, 6, 99], [0.8, 0.9, 0.9]))
  end

  def test_a_term_of_every_article_ties_none
    assert_empty PubmedClusters.ties({ 9 => [0, 1] }, {}, 2)
  end

  def test_nearest_keeps_the_strongest_ties_of_each_article
    ties = { [0, 1] => 0.9, [0, 2] => 0.5, [1, 2] => 0.1 }

    assert_equal [[0, 1], [0, 2]], PubmedClusters.nearest(ties, keep: 1).keys.sort
  end

  def test_two_tight_groups_with_a_weak_tie_are_two_communities
    ties = { [0, 1] => 1.0, [1, 2] => 1.0, [0, 2] => 1.0, [3, 4] => 1.0, [4, 5] => 1.0, [3, 5] => 1.0, [2, 3] => 0.1 }

    assert_equal [[0, 1, 2], [3, 4, 5]], PubmedClusters.communities((0..5).to_a, ties, resolution: 1.0).map(&:sort).sort
  end

  def test_home_needs_more_than_half_of_the_articles
    cluster = { 0 => 0, 1 => 0, 2 => 1 }

    assert_equal 0, PubmedClusters.home([0, 1, 2], cluster)
    assert_equal(-1, PubmedClusters.home([0, 2], cluster))
    assert_equal(-1, PubmedClusters.home(nil, cluster))
  end

  def test_a_name_leaves_out_common_terms_and_repeats
    wordings = { 'knee' => [0, 1], 'knee pain' => [0, 1], 'hip' => [0, 1], 'trial' => (0..19).to_a, 'eye' => [5, 6] }

    assert_equal 'hip, knee', PubmedClusters.name([0, 1, 2], wordings, 20)
    assert_nil PubmedClusters.name([7, 8], wordings, 20)
  end

  def test_tags_that_end_alike_are_one_wording
    points = [{ label: 'a:down-syndrome' }, { label: 'Down syndrome' }]

    assert_equal({ 'down syndrome' => [4, 5] }, PubmedClusters.wordings({ 0 => [4], 1 => [4, 5] }, points))
  end
end
