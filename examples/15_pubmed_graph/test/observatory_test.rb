# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/observatory'
require 'minitest/mock'

class AtlasObservatoryTest < Minitest::Test
  Charts  = Atlas::Observatory
  Article = Data.define(:id, :date, :title, :authors)

  def charts(**) = Charts.new(@data ||= AtlasTestRows.dataset, **)

  def field(data = AtlasTestRows.dataset)
    Charts::Layout.field(data.articles.to_h { [it.id, it.id == 1 ? [1.0, 0.0] : [0.6, 0.8]] })
  end

  # ── the slice ──
  def test_years_topics_and_types_choose_the_articles
    assert_equal [1, 2], charts.articles.map(&:id)
    assert_equal [1], charts(from: 2022).articles.map(&:id)
    assert_equal [2], charts(to: 2020).articles.map(&:id)
    assert_equal [1], charts(type: 'gene').articles.map(&:id)
    assert_empty charts(type: 'species').articles
  end

  def test_all_charts_can_be_empty
    none = charts(from: 1900, to: 1901)
    all  = none.charts

    assert_equal [], all[:topics]
    assert_equal({ years: [], topics: [], cells: [] }, all[:time])
    assert_nil all[:change][:halves]
    assert_nil none.meaning(field)[:map][:agree]
  end

  def test_the_filters_choices_do_not_depend_on_the_filters
    assert_equal charts.slice.except(:articles), charts(from: 2024).slice.except(:articles)
    assert_equal [2020, 2024], charts.slice[:years]
  end

  # ── single charts ──
  def test_every_year_between_the_first_and_the_last_is_there
    time = charts.time

    assert_equal [2020, 2021, 2022, 2023, 2024], time[:years].map { it[:year] }
    assert_equal [[2], [], [], [], [1]], time[:years].map { it[:articles] }
    assert_equal charts.articles.size, time[:cells].sum { it[:articles].size }
  end

  def test_an_entity_counts_articles_and_not_mentions
    leukemia = charts.entities[:rows].find { it[:name] == 'leukemia' }

    assert_equal [1], leukemia[:articles]
    assert_equal ['GATA1'], charts(type: 'gene').entities[:rows].map { it[:name] }
  end

  def test_the_ring_joins_entities_that_articles_share
    nodes = charts.ring(shared: 1)
    pairs = nodes[:links].map { it.values_at(:a, :b).sort }

    assert_equal [[1, 2], [1, 3], [2, 3]], pairs.sort
    assert_empty charts.ring(shared: 2)[:links]
  end

  def test_names_count_each_entity_once
    assert_equal 3, charts.names.sum { it[:count] }
    assert_equal(['1 article'], charts.names.map { it[:band] }.uniq)
  end

  def test_likeness_is_the_mean_cosine
    likeness = charts.likeness(field)
    between  = likeness[:cells].find { it[:a] != it[:b] }

    assert_in_delta 0.6, between[:value]
    assert_equal charts.topics.size, likeness[:topics].size
  end

  # ── headings ──
  def test_an_article_counts_once_in_a_branch
    tag  = ->(id, name) { Atlas::Dataset::Tag.new(id:, name:, mesh: true, article_ids: []) }
    tree = Charts::Headings.tree(tag.(1, 'a:b:c') => [1, 2], tag.(2, 'a:b:d') => [2, 3], tag.(3, 'a:b') => [4], tag.(4, 'e') => [1])
                           .to_h { [it[:id], it] }

    assert_equal [1, 2, 3, 4], tree['a:b'][:articles].sort
    assert_equal 3, tree['a:b'][:tag]
    assert_nil tree['a'][:tag]
    assert_equal ['all', 'a', 'a:b'], %w[a a:b a:b:c].map { tree[it][:up] }
    assert_in_delta 0.8, tree['a'][:to]
    assert_in_delta tree['a:b'][:to], tree['a:b:d'][:to]
    assert_in_delta tree['a:b:c'][:to], tree['a:b:d'][:from]
  end

  # ── change ──
  def test_halves_are_equal_and_in_order
    older, newer = Charts::Change.halves([3, 1, 2, 4].map { Article.new(id: it, date: Date.new(2020, it), title: '', authors: []) })

    assert_equal [[1, 2], [3, 4]], [older.map(&:id), newer.map(&:id)]
  end

  def test_chance_is_fishers_exact_test
    # The lady tasting tea: 3 of 4 right is 0.486 two-sided, all right 0.0286
    assert_in_delta 0.4857, Charts::Change.chance(3, 4, 1, 4), 0.0001
    assert_in_delta 0.0286, Charts::Change.chance(4, 4, 0, 4), 0.0001
    assert_in_delta 1.0, Charts::Change.chance(2, 4, 2, 4)
  end

  def test_terms_leaves_out_the_rare_and_the_unchanged
    term  = ->(id, *articles) { { id:, name: "term #{id}", articles: } }
    found = Charts::Change.terms([term.(1, 1, 2, 3), term.(2, 11, 12), term.(3, 1), term.(4, 1, 11)], (1..10).to_a, (11..20).to_a, least: 2, rows: 5)

    assert_equal 3, found[:compared]
    assert_equal([[2, 2], [1, -3]], found[:rows].map { it.values_at(:id, :change) })
  end

  def test_rank_correlation
    assert_in_delta 1.0, Charts::Change.rank_correlation([1, 2, 30], [4, 5, 6])
    assert_in_delta(-1.0, Charts::Change.rank_correlation([1, 2, 3], [6, 5, 4]))
    assert_nil Charts::Change.rank_correlation([1, 1, 1], [1, 2, 3])
    assert_equal [1.5, 1.5, 3.0], Charts::Change.ranks([5, 5, 7])
  end

  # ── people ──
  def test_spellings_of_a_name_are_one_person_when_they_share_a_co_author
    full = Charts::People.persons([['Lauren T Ptomey', 'Joseph Donnelly'], ['L T Ptomey', 'J E Donnelly'], ['L Ptomey', 'Ann Lee']])

    assert_equal 'Lauren T Ptomey', full['L T Ptomey']
    assert_equal 'L Ptomey', full['L Ptomey']
  end

  def test_different_people_with_one_surname_stay_apart
    people = Charts::People

    refute people.same?('Xiuqi Ma', 'Anjun Ma')
    refute people.same?('Yi Jiang', 'Yulin Jiang')
    assert people.same?('Joaquín M Espinosa', 'Joaquin Espinosa')
    assert people.same?('F Nienke Boonstra', 'Nienke Boonstra')
    assert_equal 'de Weger', people.family('Christine de Weger')
  end

  def test_a_team_is_linked_through_shared_authors
    articles = [%w[A\ One B\ Two], %w[B\ Two C\ Three], %w[C\ Three], %w[D\ Four]].each_with_index
                                                                               .map { |authors, at| Article.new(id: at, date: Date.new(2020, 1, 9 - at), title: '', authors:) }
    teams = Charts::People.teams(articles)

    assert_equal [[2, 1, 0], [3]], teams[:teams].map { |team| team[:articles].map { it[:id] } }
    assert_equal 4, teams[:authors]
  end

  # ── the map ──
  def distance(one, other) = Math.hypot(*one.zip(other).map { |a, b| a - b })

  def test_a_sparse_vector_is_read_from_its_text
    assert_equal [0.5, 0.0, -0.25], Charts::Layout.parse('{1:0.5,3:-0.25}/8')
  end

  def test_the_main_direction_is_found
    vector, value = Charts::Layout.power([[2.0, 0.0], [0.0, 1.0]])

    assert_in_delta 2.0, value
    assert_in_delta 1.0, vector.first.abs
  end

  def test_two_groups_end_up_apart_and_the_same_way_every_time
    vectors = (0...20).to_h { |id| [id, [id < 10 ? 1.0 : 0.0, id < 10 ? 0.0 : 1.0, 0.02 * id, 0.03 * (id % 3)]] }
    first   = Charts::Layout.field(vectors)
    middle  = ->(ids) { first.spots.values_at(*ids).transpose.map { it.sum / it.size } }
    one, other = middle.(0..9), middle.(10..19)
    reach   = first.spots.values_at(*0..9).map { distance(it, one) }.max

    assert_equal first.spots, Charts::Layout.field(vectors).spots
    assert_operator distance(one, other), :>, reach
    assert(first.spots.values.flatten.all? { it.between?(0, 1) })
    assert_includes 1..9, first.nearest(0, among: vectors.keys)
  end

  def test_a_map_of_few_articles
    assert_empty Charts::Layout.field({}).spots
    assert_equal 1, Charts::Layout.field({ 7 => [1.0, 0.0] }).spots.size
  end

  def test_alike_items_stand_side_by_side
    order = Charts::Layout.seriate([1, 9, 2, 8]) { |a, b| -(a - b).abs }

    assert_includes [[1, 2, 8, 9], [9, 8, 2, 1]], order
  end
end

class AtlasObservatoryRouteTest < Minitest::Test
  include Rack::Test::Methods

  def app = Atlas::App

  def test_the_charts_take_the_filters
    Atlas::Dataset.stub(:current, AtlasTestRows.dataset) do
      get '/api/observatory/charts', from: '2022', topic: '', type: '' # an empty choice is none
      body = JSON.parse(last_response.body)

      assert_equal 200, last_response.status
      assert_equal 1, body['slice']['articles']
      assert_equal %w[change entities facts journals mesh names ring slice teams time topics], body.keys.sort
    end
  end
end
