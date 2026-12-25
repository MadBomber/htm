# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::EmbeddingProfile: which model and prefix a stored embedding was made
# with, and finding the embeddings made with others
class EmbeddingProfileTest < Minitest::Test
  include EntityTestSupport

  Profile = HTM::EmbeddingProfile
  VECTOR = HTM::SqlBuilder.sanitize_embedding([0.1, 0.2, 0.3])

  def setup
    super
    Profile.reset_warnings!
    @config = HTM.config
  end

  def teardown
    @config.embedding.document_prefix = nil
    @config.embedding.query_prefix = nil
    Profile.reset_warnings!
    super
  end

  def test_storing_an_embedding_records_its_model_and_prefix
    @config.embedding.document_prefix = 'passage: '
    memory = embedded('Recorded', metadata: Sequel.pg_jsonb('source' => 'user'))

    metadata = memory.refresh.metadata.to_h
    assert_equal({ 'model' => 'custom', 'prefix' => 'passage: ' }, metadata.dig('enrichment', 'embedding').except('at'))
    assert_equal 'user', metadata['source']
  end

  def test_the_embedding_job_records_it_too
    memory = node('Embedded by the job')

    HTM::Jobs::GenerateEmbeddingJob.perform(node_id: memory.id)

    assert_equal 'custom', memory.refresh.metadata.dig('enrichment', 'embedding', 'model')
  end

  def test_an_embedding_made_in_a_batch_is_recorded_as_one_made_alone
    @config.embedding.document_prefix = 'passage: '
    alone, *together = Array.new(3) { node("Embedded #{it}") }
    single = @config.embedding_generator
    single.define_singleton_method(:batch) { |texts| texts.map(&single) }

    HTM::Jobs::GenerateEmbeddingJob.perform(node_id: alone.id)
    HTM::EmbeddingService.stub(:generate, ->(*) { flunk 'the batch was not used' }) do
      HTM::Jobs::GenerateEmbeddingsBatchJob.perform(node_ids: together.map(&:id))
    end
    stamps = [alone, *together].map { it.refresh.metadata.dig('enrichment', 'embedding')&.except('at') }

    assert_equal [{ 'model' => 'custom', 'prefix' => 'passage: ' }] * 3, stamps.map(&:to_h)
  end

  def test_other_updates_and_a_cleared_embedding_record_nothing
    memory = node('Untouched')
    memory.update(token_count: 9)
    memory.update(embedding: nil, embedding_dimension: nil)

    assert_nil memory.refresh.metadata&.dig('enrichment')
  end

  def test_a_changed_prefix_makes_the_embedding_stale
    memory = embedded('Made without a prefix')
    refute_includes stale_ids, memory.id

    @config.embedding.document_prefix = 'passage: '
    assert_includes stale_ids, memory.id

    memory.update(embedding: HTM::SqlBuilder.sanitize_embedding([0.3, 0.2, 0.1]))
    refute_includes stale_ids, memory.id
  end

  def test_an_unrecorded_embedding_is_stale_only_under_a_prefix
    memory = unrecorded('From before the record')
    refute_includes stale_ids, memory.id

    @config.embedding.document_prefix = 'passage: '
    assert_includes stale_ids, memory.id
  end

  def test_a_node_without_an_embedding_is_never_stale
    memory = node('Not embedded')
    @config.embedding.document_prefix = 'passage: '

    refute_includes stale_ids, memory.id
  end

  def test_it_warns_once_for_each_profile
    unrecorded('From before the record')
    @config.embedding.document_prefix = 'passage: '

    warnings = logged { 2.times { Profile.warn_if_stale } }

    assert_equal 1, warnings.scan('htm db rebuild_embeddings').size
    assert_includes logged { with_prefix('other: ') { Profile.warn_if_stale } }, 'other: '
  end

  def test_a_failing_check_never_reaches_the_search
    Profile.stub(:stale?, ->(*) { raise Sequel::DatabaseError, 'timeout' }) do
      refute Profile.warn_if_stale
    end
  end

  def test_a_change_of_prefix_changes_the_cache_key
    before = Profile.query_key
    @config.embedding.query_prefix = 'query: '

    refute_equal before, Profile.query_key
  end

  private

  def embedded(content, **) = node(content, **).tap { it.update(embedding: VECTOR, embedding_dimension: 3) }

  # An embedding stored the way HTM stored it before it kept a record
  def unrecorded(content)
    node(content).tap { HTM.db[:nodes].where(id: it.id).update(embedding: VECTOR, embedding_dimension: 3) }
  end

  def stale_ids = Profile.stale.select_map(:id)

  def with_prefix(prefix)
    @config.embedding.document_prefix = prefix
    yield
  end

  # What the block logs
  def logged
    original = @config.logger
    output = StringIO.new
    @config.logger = Logger.new(output)
    yield
    output.string
  ensure
    @config.logger = original
  end
end
