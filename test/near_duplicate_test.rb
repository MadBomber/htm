# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'minitest/mock'

# HTM::NearDuplicate (write-time merge of near duplicates) and
# HTM::NodeMerge (the fold it shares with the consolidator)
class NearDuplicateTest < Minitest::Test
  include ExactNeighbors
  include EntityTestSupport

  WORDING = HTM::NearDuplicate::Wording

  # An embedding dimension no other test uses, so only this test's nodes are neighbors
  DIMENSION = 7

  Text = Struct.new(:id, :content, :created_at)

  def setup
    super
    @sources = []
    HTM.configure do |config|
      config.dedup.enabled = true
      config.dedup.max_distance = 0.05
    end
  end

  def teardown
    super
    return unless database_available? && @marker

    HTM::Models::FileSource.where(id: @sources.map(&:id)).delete if @sources&.any?
    HTM::Models::Tag.where(Sequel.like(:name, "nd#{@marker.downcase}%")).delete
  end

  # Wording (no database)

  def test_distinct_words_are_lower_case_and_unique
    assert_equal %w[the cache is enabled], WORDING.distinct_words('The cache is enabled, the CACHE.')
    assert_equal ["don't", 'stop'], WORDING.distinct_words("Don't stop")
  end

  def test_richness_counts_distinct_words_then_characters
    assert_equal [3, 16], WORDING.richness(' alpha beta gamma ')
    assert_equal [1, 11], WORDING.richness('alpha alpha')
  end

  def test_richer_first_prefers_more_words_then_longer_text_then_the_older_node
    now = Time.now
    short = Text.new(1, 'alpha beta', now - 60)
    long  = Text.new(2, 'alpha beta gamma', now)
    assert_equal [long, short], WORDING.richer_first([short, long])

    padded = Text.new(3, 'alpha  beta!!', now)
    assert_equal [padded, short], WORDING.richer_first([short, padded])

    older = Text.new(5, 'alpha beta', now - 120)
    assert_equal [older, short], WORDING.richer_first([short, older])

    same_time = Text.new(4, 'alpha beta', now - 60)
    assert_equal [short, same_time], WORDING.richer_first([same_time, short])
  end

  def test_critical_terms_are_numbers_negations_and_calendar_names
    assert_equal %w[17 not tuesday], WORDING.critical_terms('PostgreSQL 17 is not deployed on Tuesday')
    assert_equal ['3.5', 'not'], WORDING.critical_terms("Version 3.5 isn't ready")
    assert_empty WORDING.critical_terms('The cache is enabled')
  end

  def test_conflict_when_critical_terms_differ
    assert WORDING.conflict?('Staging runs PostgreSQL 16', 'Staging runs PostgreSQL 17')
    assert WORDING.conflict?('We deploy on Tuesday', 'We deploy on Thursday')
    assert WORDING.conflict?('The cache is enabled', 'The cache is not enabled')
    refute WORDING.conflict?('Staging runs PostgreSQL 17', 'The staging database is PostgreSQL 17')
  end

  # NodeMerge

  def test_fold_moves_tags_robot_links_and_counts_without_touching_updated_at
    robot = HTM::Models::Robot.create(name: named('robot'))
    keep = node('keep', access_count: 2, restated_count: 1, last_accessed: Time.now - 3600)
    drop = node('drop', access_count: 3, restated_count: 4, last_accessed: Time.now - 60)
    drop.add_tags(["nd#{@marker.downcase}:moved"])
    HTM::Models::RobotNode.create(robot_id: robot.id, node_id: drop.id, remember_count: 2)
    stamp = keep.updated_at

    assert_equal [drop.id], HTM::NodeMerge.fold(keep, [drop], process: 'dedup', reason: 'test')

    keep.refresh
    assert_equal [5, 5], [keep.access_count, keep.restated_count]
    assert_in_delta drop.last_accessed.to_f, keep.last_accessed.to_f, 1
    assert_equal ["nd#{@marker.downcase}:moved"], keep.tag_names
    assert_equal 2, HTM::Models::RobotNode.first(robot_id: robot.id, node_id: keep.id).remember_count
    assert_equal stamp.to_f, keep.updated_at.to_f
    assert HTM::Models::Node.with_deleted.first(id: drop.id).deleted?
    assert_equal 'dedup', merged_link(drop, keep).process
  ensure
    HTM::Models::RobotNode.with_deleted.where(robot_id: robot.id).delete if robot
    robot&.destroy
  end

  def test_fold_widens_the_event_span
    keep = node('keep', occurred_at: Time.utc(2026, 3, 2))
    drop = node('drop', occurred_at: Time.utc(2026, 3, 1), occurred_until: Time.utc(2026, 3, 5))

    HTM::NodeMerge.fold(keep, [drop])

    keep.refresh
    assert_equal Time.utc(2026, 3, 1), keep.occurred_at.utc
    assert_equal Time.utc(2026, 3, 5), keep.occurred_until.utc
  end

  # NearDuplicate.merge

  def test_merges_a_close_pair_keeping_the_richer_text_and_summing_the_counts
    poor = embedded('Staging uses PostgreSQL', [1, 0], restated_count: 2)
    rich = embedded('The staging database uses PostgreSQL', [1, 0.05])

    result = HTM::NearDuplicate.merge(poor.id)

    assert_equal [rich.id, poor.id], result.values_at(:kept, :dropped)
    assert_operator result[:distance], :<=, 0.05
    assert_equal 3, rich.refresh.restated_count
    assert_nil HTM::Models::Node.first(id: poor.id)
    link = merged_link(poor, rich)
    assert_equal 'dedup', link.process
    assert_match(/near-duplicate at cosine distance/, link.reason)
  end

  def test_does_nothing_when_disabled
    HTM.configure { it.dedup.enabled = false }
    first = embedded('Staging uses PostgreSQL', [1, 0])
    embedded('The staging database uses PostgreSQL', [1, 0.05])

    assert_nil HTM::NearDuplicate.merge(first.id)
    assert HTM::Models::Node.first(id: first.id)
  end

  def test_dedup_is_off_by_default
    HTM.reset_configuration!

    refute HTM.config.dedup_enabled
    assert_in_delta 0.05, HTM.config.dedup_max_distance
  end

  def test_leaves_a_pair_farther_than_max_distance
    first = embedded('Staging uses PostgreSQL', [1, 0])
    embedded('The staging database uses PostgreSQL', [1, 0.5])

    assert_nil HTM::NearDuplicate.merge(first.id)
  end

  def test_leaves_file_chunks_on_either_side
    chunk = embedded('Staging uses PostgreSQL', [1, 0], source_id: file_source.id)
    plain = embedded('The staging database uses PostgreSQL', [1, 0.05])

    assert_nil HTM::NearDuplicate.merge(chunk.id)
    assert_nil HTM::NearDuplicate.merge(plain.id)
  end

  def test_leaves_a_proposition_of_a_file_chunk
    chunk = node('chunk', source_id: file_source.id)
    from_chunk = embedded_proposition('Staging uses PostgreSQL', [1, 0], chunk)
    other = embedded_proposition('The staging database uses PostgreSQL', [1, 0.05], node('source'))

    assert_nil HTM::NearDuplicate.merge(from_chunk.id)
    assert_nil HTM::NearDuplicate.merge(other.id)
  end

  def test_leaves_a_proposition_and_a_plain_node
    source = embedded('Staging uses PostgreSQL', [1, 0])
    fact = embedded_proposition('The staging database uses PostgreSQL', [1, 0.05], source)
    embedded('Staging database uses PostgreSQL now', [1, 0.04])

    assert_nil HTM::NearDuplicate.merge(fact.id)
  end

  def test_leaves_sibling_propositions_but_merges_propositions_of_two_sources
    source = node('source')
    first = embedded_proposition('Staging uses PostgreSQL', [1, 0], source)
    embedded_proposition('The staging database uses PostgreSQL', [1, 0.05], source)
    assert_nil HTM::NearDuplicate.merge(first.id)

    cousin = embedded_proposition('Our staging database uses PostgreSQL', [1, 0.005], node('other source'))
    assert_equal first.id, HTM::NearDuplicate.merge(cousin.id)&.fetch(:dropped)
  end

  def test_leaves_nodes_known_different_ways_or_only_inferred
    first = embedded('Staging uses PostgreSQL', [1, 0])
    embedded('The staging database uses PostgreSQL', [1, 0.05], epistemic_status: 'hypothesis')
    assert_nil HTM::NearDuplicate.merge(first.id)

    guess = embedded('Staging probably uses PostgreSQL', [0, 1], epistemic_status: 'inferred')
    embedded('Staging most probably uses PostgreSQL', [0.05, 1], epistemic_status: 'inferred')
    assert_nil HTM::NearDuplicate.merge(guess.id)
  end

  def test_leaves_a_node_with_a_closed_validity
    first = embedded('Staging uses PostgreSQL', [1, 0])
    embedded('The staging database uses PostgreSQL', [1, 0.05], valid_from: Time.now - 3600, valid_until: Time.now)

    assert_nil HTM::NearDuplicate.merge(first.id)
  end

  def test_leaves_nodes_naming_different_entities_of_one_type
    alice = embedded('Alice leads the staging migration', [1, 0])
    bob = embedded('Bob leads the staging migration', [1, 0.05])
    mention(alice, entity('Alice'))
    mention(bob, entity('Bob'))

    assert_equal :entities_disagree, HTM::NearDuplicate.refusal(alice, bob)
    assert_nil HTM::NearDuplicate.merge(alice.id)
  end

  def test_waits_for_entities_then_merges_after_them
    HTM.configure { it.entity.enabled = true }
    first = embedded('Staging uses PostgreSQL', [1, 0])
    second = embedded('The staging database uses PostgreSQL', [1, 0.05])

    assert_nil HTM::NearDuplicate.merge(second.id), 'entities not examined yet'

    HTM::EnrichmentStamp.mark(first.id, HTM::Jobs::GenerateEntitiesJob::STAMP)
    assert_empty HTM::NearDuplicate.after_entities(first), 'the other node is still pending'

    HTM::EnrichmentStamp.mark(second.id, HTM::Jobs::GenerateEntitiesJob::STAMP)
    merged = HTM::NearDuplicate.after_entities(second)
    assert_equal([[second.id, first.id]], merged.map { it.values_at(:kept, :dropped) })
  end

  def test_a_wording_conflict_falls_through_to_the_next_neighbor
    node_a = embedded('We deploy staging on Tuesday', [1, 0])
    embedded('We deploy staging on Thursday', [1, 0.01])
    same_day = embedded('We deploy the staging stack on Tuesday', [1, 0.04])

    result = HTM::NearDuplicate.merge(node_a.id)

    assert_equal [same_day.id, node_a.id], result.values_at(:kept, :dropped)
  end

  def test_merge_safely_logs_instead_of_raising
    logged = []
    HTM::NearDuplicate.stub(:merge, ->(*, **) { raise 'boom' }) do
      HTM.logger.stub(:error, ->(message) { logged << message }) do
        assert_nil HTM::NearDuplicate.merge_safely(1)
      end
    end
    assert_match(/merge failed for node 1: RuntimeError: boom/, logged.first)
  end

  def test_two_concurrent_merges_of_one_pair_merge_once
    first = embedded('Staging uses PostgreSQL', [1, 0])
    second = embedded('The staging database uses PostgreSQL', [1, 0.01])

    [first, second].map { |fact| Thread.new { HTM::NearDuplicate.merge(fact.id) } }.each(&:join)

    ids = [first.id, second.id]
    assert_equal 1, HTM::Models::Node.where(id: ids).count
    assert_equal 2, HTM::Models::Node.where(id: ids).get(:restated_count)
    assert_equal 1, HTM::Models::NodeLink.where(kind: 'merged_into', from_node_id: ids).count
  end

  # GenerateEmbeddingJob

  def test_embedding_job_merges_and_relates_the_survivor
    rich = embedded('The staging database uses PostgreSQL', [1, 0])
    poor = node('Staging uses PostgreSQL')
    queued = []
    result = { storage_embedding: vector([1, 0.01]), dimension: DIMENSION }

    HTM::EmbeddingService.stub(:generate, result) do
      HTM::JobAdapter.stub(:enqueue, ->(job, **args) { queued << [job, args] }) do
        HTM::Jobs::GenerateEmbeddingJob.perform(node_id: poor.id)
      end
    end

    assert_nil HTM::Models::Node.first(id: poor.id)
    assert_equal [[HTM::Jobs::GenerateRelationshipsJob, { node_id: rich.id }]], queued
  end

  private

  # A sparsevec literal of +values+ padded to DIMENSION
  def vector(values) = HTM::SqlBuilder.sanitize_embedding(values + ([0] * (DIMENSION - values.size)))

  def embedded(text, values, **attributes)
    node(text, **attributes).tap { set_embedding(it, values) }
  end

  def embedded_proposition(text, values, source)
    proposition(text, source).tap { set_embedding(it, values) }
  end

  def set_embedding(node, values)
    HTM.db[:nodes].where(id: node.id).update(embedding: vector(values), embedding_dimension: DIMENSION)
    node.refresh
  end

  def file_source
    key = "nd-#{@marker}-#{@sources.size}"
    HTM::Models::FileSource.create(file_path: "/nonexistent/#{key}.md", file_hash: key, mtime: Time.now,
                                   last_synced_at: Time.now).tap { @sources << it }
  end

  def merged_link(from, to) = HTM::Models::NodeLink.first(from_node_id: from.id, to_node_id: to.id, kind: 'merged_into')
end
