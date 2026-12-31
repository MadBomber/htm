# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/reader'

class AtlasMentionsTest < Minitest::Test
  def split(text, names) = Atlas::Mentions.split(text, names)

  def test_names_are_cut_out_of_the_text
    assert_equal [['Cytarabine treats '], ['Leukemia', 1], ['.']], split('Cytarabine treats Leukemia.', { 'leukemia' => 1 })
    assert_equal [['Nothing here']], split('Nothing here', { 'leukemia' => 1 })
    assert_equal [['Nothing here']], split('Nothing here', {})
  end

  def test_the_longest_name_wins
    names = { 'leukemia' => 1, 'acute myeloid leukemia' => 2 }

    assert_equal [['acute myeloid leukemia', 2], [' and '], ['leukemia', 1]], split('acute myeloid leukemia and leukemia', names)
  end

  def test_an_abbreviation_keeps_its_case_and_a_name_is_a_whole_word
    names = { 'AS' => 1, 'brain' => 2 }

    assert_equal [['as '], ['AS', 1], [' in brains']], split('as AS in brains', names)
  end

  def test_an_abbreviation_after_a_hyphen_is_part_of_another_name
    assert_equal [['Chef-ID and '], ['ID', 1]], split('Chef-ID and ID', { 'ID' => 1 })
  end

  def test_names_are_not_patterns_and_the_text_stays_whole
    text = 'IL-6 (gp130+) rose. IL-6!'
    pieces = split(text, { '(gp130+)' => 1, 'IL-6' => 2, '' => 3 })

    assert_equal text, pieces.map(&:first).join
    assert_equal [2, 1, 2], pieces.filter_map(&:last).grep(Integer)
  end

  def test_the_first_of_two_entities_with_one_name_counts
    assert_equal [['GH', 5]], split('GH', [['GH', 5]].to_h.merge('gh' => 6))
  end
end

class AtlasReaderTest < Minitest::Test
  # Stands in for the database
  Facts = Data.define(:near, :found, :known) do
    def initialize(near: {}, found: [], known: {}) = super
    def memory(id) = { id: }
    def surfaces(_id) = found
    def neighbours(_id) = near
    def related(_id) = []
    def terms(paths) = known.slice(*paths)
  end

  def data = @data ||= AtlasTestRows.dataset
  def reader(world = data, **) = Atlas::Reader.new(world, facts: Facts.new(**))

  def test_what_is_not_there_is_nil
    %i[article proposition entity tag topic].each { assert_nil reader.public_send(it, 999), it }
  end

  def test_an_article_comes_with_what_belongs_to_it
    article = reader.article(1)

    assert_equal 'Trisomy and leukemia', article[:name]
    assert_includes article[:abstract], ['leukemia', 1]
    assert_equal [11, 12], article[:propositions].map { it[:id] }
    assert_equal({ 'leukemia' => 2, 'cytarabine' => 1, 'GATA1' => 1 }, article[:entities].to_h { [it[:name], it[:propositions]] })
    assert(article[:tags].all? { it[:mesh] })
    assert_equal ['diseases', 'neoplasms', 'leukemia'], article[:tags].find { it[:id] == 1 }[:path]
  end

  def test_a_name_htm_found_in_the_text_is_marked_as_the_entity_it_went_into
    article = reader(found: [['Trisomy', 4]]).article(1)

    assert_includes article[:abstract], ['Trisomy', 1]
  end

  def test_similar_articles_say_why
    rows  = AtlasTestRows.rows
    rows[:memories] << AtlasTestRows.article(3, 'More on leukemia')
    rows[:mentions] << { node_id: 3, entity_id: 1 }
    found = reader(AtlasTestRows.dataset(**rows), near: { 2 => 0.8, 3 => 0.7 }).article(1)[:similar]

    assert_equal [3, 2], found.map { it[:id] }, 'both close in text and sharing an entity comes first'
    assert_equal ['leukemia'], found.first[:shared].map { it[:name] }
    assert_in_delta 0.8, found.last[:text]
    assert_empty found.last[:shared]
  end

  def test_a_proposition_knows_its_place
    place = reader.proposition(12)[:place]

    assert_equal({ at: 2, of: 2, before: 11, after: nil }, place)
    assert_nil reader.proposition(11)[:place][:before]
  end

  def test_similar_propositions_come_from_htms_links_in_either_direction
    links = [{ source_id: 21, target_id: 11, origin: 'embedding_similarity', weight: 0.9 }, { source_id: 11, target_id: 12, origin: 'embedding_similarity', weight: 0.75 },
             { source_id: 11, target_id: 21, origin: 'embedding_similarity', weight: 0.9 }, { source_id: 11, target_id: 12, origin: 'entity_cooccurrence', weight: 1.0 }]
    similar = reader(AtlasTestRows.dataset(relationships: links)).proposition(11)[:similar]

    assert_equal [[21, 0.9], [12, 0.75]], similar.map { it.values_at(:id, :weight) }
  end

  def test_an_entity_says_what_it_is_named_with
    entity = reader.entity(4)

    assert_equal 1, entity[:id], 'a merged entity gives the one it went into'
    assert_equal ['blood cancer'], entity[:aliases]
    assert_equal({ 'chemical' => 1, 'gene' => 1 }, entity[:goes_with].to_h { [it[:type], it[:sentences]] })
    assert_equal [2020, 2024], entity[:years].map(&:first).minmax
    assert_equal 1, entity[:years].to_h[2024]
  end

  def test_a_tags_place_in_the_tree
    tag = reader(known: { 'diseases:down-syndrome' => { label: 'Down Syndrome', code: 'D004314', synonyms: [], elsewhere: [] } }).tag(3)

    assert_equal 'Down Syndrome', tag[:name]
    assert_equal [['diseases', nil, 2], ['Down Syndrome', 3, 2]], tag[:path].map { it.values_at(:label, :id, :articles) }
    assert_equal [[1, ['neoplasms']]], tag[:siblings].map { it.values_at(:id, :via) }
    assert_equal 'D004314', tag[:term][:code]
  end

  def test_only_the_nearest_used_tags_are_below
    tags  = %w[a:b a:b:c a:d:e].each_with_index.map { |name, i| { id: i + 1, name:, vocabulary_term_id: 1 } }
    world = AtlasTestRows.dataset(tags:, taggings: [])

    assert_equal %w[a:b a:d:e], reader(world).used_below('a').map(&:name).sort
    assert_equal %w[a:b:c], reader(world).used_below('a:b').map(&:name)
    assert_equal %w[a:b a:d:e], reader(world).used_below('').map(&:name).sort
  end

  def test_what_sets_articles_apart_is_what_the_others_lack
    here = reader.distinctive([data.article(1)], :tag_ids)

    assert_equal [1], here.map(&:first), 'the tag both articles have says nothing'
    assert_equal({ here: 1, there: 0, here_of: 1, there_of: 1 }, here.first.last)
  end
end

# The endpoints, on rows made here
class AtlasReaderRouteTest < Minitest::Test
  include Rack::Test::Methods

  def app = Atlas::App

  def setup
    Atlas::Dataset.instance_variable_set(:@current, AtlasTestRows.dataset)
  end

  def teardown = Atlas::Dataset.instance_variable_set(:@current, nil)

  def test_something_that_is_not_there
    %w[/api/articles/999 /api/topics/x /api/entities/-1].each do |path|
      get path

      assert_equal 404, last_response.status, path
      assert JSON.parse(last_response.body)['error']
    end
  end

  def test_a_topic
    get '/api/topics/0'

    assert_equal 200, last_response.status
    assert_equal 'topic', JSON.parse(last_response.body)['kind']
  end
end
