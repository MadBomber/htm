# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# restated_count (how often a memory was stated) and the access count the
# searches keep (how often it was recalled)
class RestatedCountTest < Minitest::Test
  include EntityTestSupport
  include ExactNeighbors

  module NoEmbedding
    def self.embed(_text) = []
  end

  # Embeds every query as one fixed vector
  module FixedEmbedding
    VECTOR = Array.new(768) { |i| [5, 700].include?(i) ? 1.0 : 0.0 }.freeze

    def self.embed(_text) = VECTOR
  end

  def setup
    super
    @htm = HTM.new(robot_name: named('restated'))
    @ltm = HTM::LongTermMemory.new(HTM.config)
  end

  def teardown
    if database_available? && @marker
      robot = HTM::Models::Robot.first(name: named('restated'))
      HTM::Models::RobotNode.with_deleted.where(robot_id: robot.id).delete if robot
      tag_ids = HTM::Models::Tag.where(Sequel.like(:name, "rc#{@marker.downcase}%")).select_map(:id)
      HTM::Models::NodeTag.dataset.unfiltered.where(tag_id: tag_ids).delete
      HTM::Models::Tag.where(id: tag_ids).delete
      super
      robot&.destroy
    else
      super
    end
  end

  # Stating

  def test_a_node_is_stated_once_when_created
    assert_equal 1, node('fresh').restated_count
  end

  def test_remembering_the_same_content_again_counts_a_restatement
    content = "The deploy runs at noon #{@marker}"
    id = @htm.remember(content)
    assert_equal id, @htm.remember(content)

    assert_equal 2, HTM::Models::Node[id].restated_count
    assert_equal 2, HTM::Models::RobotNode.first(node_id: id).remember_count
  end

  def test_remembering_forgotten_content_restores_and_counts_it
    content = "The cache lives in Redis #{@marker}"
    id = @htm.remember(content)
    @htm.forget(id)

    assert_equal id, @htm.remember(content)
    assert_equal 2, HTM::Models::Node[id].restated_count
  end

  def test_restated_score_grows_logarithmically_to_one
    score = ->(count) { @ltm.send(:restated_score, count) }

    assert_in_delta 0.0, score.call(nil)
    assert_in_delta 0.0, score.call(1)
    assert_in_delta 0.2, score.call(2)
    assert_in_delta 1.0, score.call(32)
    assert_in_delta 1.0, score.call(1000)
  end

  def test_a_restated_memory_scores_higher
    once = { 'similarity' => 0.5, 'created_at' => Time.now, 'access_count' => 0, 'restated_count' => 1 }
    often = once.merge('restated_count' => 8)

    assert_operator @ltm.calculate_relevance(node: often, node_tags: []),
                    :>, @ltm.calculate_relevance(node: once, node_tags: [])
  end

  def test_the_relevance_weights_include_the_restated_weight
    config = HTM::Config.new
    config.relevance.restated_weight = 0.3

    error = assert_raises(Anyway::Config::ValidationError) { config.validate_settings! }
    assert_match(/relevance weights/, error.message)
  end

  def test_dedup_max_distance_must_be_between_zero_and_one
    config = HTM::Config.new
    config.dedup.max_distance = 1.5

    error = assert_raises(Anyway::Config::ValidationError) { config.validate_settings! }
    assert_match(/dedup.max_distance/, error.message)
  end

  def test_the_archivist_leaves_a_restated_memory_warm
    cold_after = Time.now - (400 * 86_400)
    tag = "rc#{@marker.downcase}:cold"
    once = node('said once', last_accessed: cold_after).tap { it.add_tags([tag]) }
    twice = node('said twice', last_accessed: cold_after, restated_count: 2).tap { it.add_tags([tag]) }

    team = HTM::Robots::Teams::Archivist.new(settings: HTM::Robots.settings)
    cold = team.send(:cold_groups).flat_map { it[:node_ids] }

    assert_includes cold, once.id
    refute_includes cold, twice.id
  end

  def test_the_node_brief_shows_how_often_a_memory_was_said
    fact = node('said thrice', restated_count: 3, access_count: 2)

    assert_includes HTM::Robots::NodeBrief.entry(fact), 'used 2x, said 3x,'
  end

  # Access tracking

  def test_fulltext_search_counts_the_rows_it_returns_once_cached_or_not
    found, missed = searchable

    2.times { assert_equal found, ids(@ltm.search_fulltext(query: @marker, limit: 2)) }

    assert_accessed(found, 2, missed)
  end

  def test_vector_search_counts_the_rows_it_returns
    target = node('vector target')
    HTM.db[:nodes].where(id: target.id)
       .update(embedding: HTM::SqlBuilder.sanitize_embedding(FixedEmbedding::VECTOR), embedding_dimension: 768)

    2.times do
      rows = @ltm.search(query: 'anything', limit: 1, embedding_service: FixedEmbedding)
      assert_equal [target.id], ids(rows)
    end

    assert_accessed([target.id], 2, [])
  end

  def test_hybrid_search_counts_the_rows_it_returns
    found, missed = searchable

    2.times do
      rows = @ltm.search_hybrid(query: @marker, limit: 2, embedding_service: NoEmbedding)
      assert_equal found.sort, ids(rows).sort
    end

    assert_accessed(found, 2, missed)
  end

  def test_relevance_search_counts_the_rows_it_returns_not_the_candidates
    found, missed = searchable

    rows = @ltm.search_with_relevance(query: @marker, limit: 2)
    returned = ids(rows)
    assert_equal 2, returned.size

    assert_accessed(returned, 1, (found + missed) - returned)
  end

  def test_relevance_search_without_a_query_counts_the_rows_it_returns
    mine = searchable.flatten
    before = counts(HTM::Models::Node.select_map(:id))

    rows = @ltm.search_with_relevance(limit: 2, filters: HTM::SearchFilters.build(timeframe: (Time.now - 60)..Time.now))
    returned = ids(rows)

    after = counts(before.keys)
    changed = after.reject { |id, count| count == before[id] }
    assert_equal returned.sort, changed.keys.sort
    assert(changed.all? { |id, count| count == before[id] + 1 })
    assert_operator mine.size, :>=, returned.size
  end

  def test_tag_search_counts_the_rows_it_returns
    tag = "rc#{@marker.downcase}:tagged"
    tagged = Array.new(2) { node("tagged #{it}").tap { |n| n.add_tags([tag]) } }
    other = node('untagged')

    2.times { assert_equal tagged.map(&:id).sort, ids(@ltm.search_by_tags(tags: [tag])).sort }

    assert_accessed(tagged.map(&:id), 2, [other.id])
  end

  def test_update_last_accessed_leaves_updated_at_alone
    fact = node('touched')
    stamp = fact.updated_at

    @ltm.update_last_accessed(fact.id)

    fact.refresh
    refute_nil fact.last_accessed
    assert_equal stamp.to_f, fact.updated_at.to_f
  end

  private

  # Three nodes the full-text search finds by the marker; a limit of 2
  # returns the first two
  #
  # @return [Array(Array<Integer>, Array<Integer>)] the ids found and the id missed
  def searchable
    rows = [node("#{@marker} #{@marker} first"), node("#{@marker} #{@marker} second"), node('third')]
    stamps(rows.map(&:id))
    found = ids(@ltm.send(:search_fulltext_uncached, query: @marker, limit: 2, filters: HTM::SearchFilters.none))
    [found, rows.map(&:id) - found]
  end

  def ids(rows) = rows.map { it['id'] }

  def counts(node_ids) = HTM.db[:nodes].where(id: node_ids).to_h { [it[:id], it[:access_count]] }

  def stamps(node_ids)
    @stamps = HTM.db[:nodes].where(id: node_ids).to_h { [it[:id], it[:updated_at]] }
  end

  # Each of +found+ was accessed +times+, none of +missed+ was, and no
  # updated_at changed
  def assert_accessed(found, times, missed)
    assert_equal found.to_h { [it, times] }, counts(found)
    assert_equal missed.to_h { [it, 0] }, counts(missed)
    (@stamps || {}).each { |id, stamp| assert_equal stamp, HTM.db[:nodes].where(id:).get(:updated_at), "updated_at of #{id}" }
  end
end
