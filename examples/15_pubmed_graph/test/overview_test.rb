# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'
require_relative '../lib/atlas/overview'
require_relative '../lib/atlas/routes/overview'

class AtlasOverviewTest < Minitest::Test
  include Rack::Test::Methods

  Entity = Atlas::Dataset::Entity

  def app = Class.new(Atlas::App) { register Atlas::Routes::Overview }
  def data = @data ||= AtlasTestRows.dataset

  # A dataset in which exercise is tried twice in people with obesity
  def world
    rows = AtlasTestRows.rows
    AtlasTestRows.dataset(
      entities: rows[:entities] + [{ id: 5, name: 'obesity', entity_type: 'disease', merged_into_id: nil }],
      mentions: [{ node_id: 1, entity_id: 5 }, { node_id: 2, entity_id: 5 }],
      tags: [{ id: 1, name: 'activities:exercise', vocabulary_term_id: 1 }, { id: 2, name: 'diseases:obesity', vocabulary_term_id: 2 },
             { id: 3, name: 'nutrition:obesity', vocabulary_term_id: 2 }],
      taggings: [{ node_id: 1, tag_id: 1 }, { node_id: 2, tag_id: 1 }, { node_id: 1, tag_id: 2 }, { node_id: 1, tag_id: 3 }]
    )
  end

  def topic(*article_ids) = Atlas::Dataset::Topic.new(id: 0, name: 'exercise, obesity', article_ids:)

  def test_the_split_parts_the_articles_most_evenly
    assert_equal 2020, Atlas::Overview.split_year([2016, 2017, 2019, 2020, 2021, nil, 2024])
    assert_nil Atlas::Overview.split_year([2020, 2020])
    assert_nil Atlas::Overview.split_year([])
  end

  def test_a_probe_joins_an_entity_and_every_place_of_its_heading
    probe = Atlas::Overview.probes(world).first

    assert_equal 'obesity', probe[:name]
    assert_equal [1, 2], probe[:found].sort
    assert_equal [1], probe[:mesh]
  end

  def test_free_tags_are_no_probe
    assert_empty Atlas::Overview.probes(AtlasTestRows.dataset(tags: [{ id: 1, name: 'x:leukemia', vocabulary_term_id: nil }]))
  end

  def test_entities_are_grouped_by_type_and_ranked
    all = [Entity.new(id: 1, name: 'b', type: 'gene', aliases: [], article_ids: [1], proposition_ids: []),
           Entity.new(id: 2, name: 'a', type: 'gene', aliases: [], article_ids: [1, 2], proposition_ids: []),
           Entity.new(id: 3, name: 'c', type: 'disease', aliases: [], article_ids: [], proposition_ids: [])]
    first, second = Atlas::Overview.entities(all, limit: 1)

    assert_equal({ type: 'gene', of: 2, top: [{ id: 2, name: 'a', articles: 2 }] }, first)
    assert_equal 'disease', second[:type]
  end

  def test_a_question_asks_about_the_treatment_first
    question = Atlas::Overview.question(topic(1, 2), world)

    assert_equal 'Does exercise help people with obesity?', question[:text]
    assert_equal 2, question[:articles]
  end

  def test_no_question_without_enough_articles
    assert_nil Atlas::Overview.question(topic(1), world)
  end

  def test_growing_needs_a_split_and_enough_articles
    assert_nil Atlas::Overview.growing(data, nil)
    assert_nil Atlas::Overview.growing(data, 2024)
  end

  def test_an_article_keeps_only_its_closest_texts
    points = [1, 2, 3].map { { id: it, kind: 'article' } } + [{ id: 9, kind: 'proposition' }]
    graph  = { points:, layers: { similar: [0, 1, 0, 3, 0, 2, 1, 2] } }

    assert_equal [[1, 2], [1, 3]], Atlas::Overview.lines(graph, each: 1).map(&:to_a)
  end

  def test_newest_is_first
    assert_equal [1, 2], Atlas::Overview.newest(data.articles).map(&:id)
  end

  def test_the_endpoint_brings_every_part
    world_data = data
    Atlas::Dataset.stub(:current, world_data) { get '/api/overview' }
    body = JSON.parse(last_response.body)

    assert_equal 200, last_response.status
    assert_equal %w[articles counts entities growing lines newest probes questions split topics], body.keys.sort
    assert_equal [2, 1], body['articles'].map { it['id'] }
  end
end
