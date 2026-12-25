# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

# nodes.embedding is a pgvector sparsevec: HTM::SqlBuilder writes and reads
# the literal, and the Node model returns a dense Array.
class SparseEmbeddingTest < Minitest::Test
  include ExactNeighbors

  DIM = HTM::SqlBuilder::MAX_EMBEDDING_DIMENSION

  def teardown
    return unless @nodes && database_available?

    HTM::Models::Node.dataset.unfiltered.where(id: @nodes.map(&:id)).delete
  end

  # SqlBuilder.sanitize_embedding

  def test_sanitize_embedding_uses_one_based_positions_and_drops_zeros
    assert_equal "{1:0.5,4:-0.25}/#{DIM}", HTM::SqlBuilder.sanitize_embedding([0.5, 0, 0.0, -0.25])
  end

  def test_sanitize_embedding_accepts_integers
    assert_equal "{1:1.0,2:2.0}/#{DIM}", HTM::SqlBuilder.sanitize_embedding([1, 2])
  end

  def test_sanitize_embedding_accepts_custom_dimension
    assert_equal "{2:0.1}/8", HTM::SqlBuilder.sanitize_embedding([0, 0.1], dimension: 8)
  end

  def test_sanitize_embedding_of_all_zeros_is_empty
    assert_equal "{}/#{DIM}", HTM::SqlBuilder.sanitize_embedding([0.0, 0.0])
  end

  def test_sanitize_embedding_rejects_non_arrays
    assert_raises(ArgumentError) { HTM::SqlBuilder.sanitize_embedding("[0.1]") }
  end

  def test_sanitize_embedding_rejects_empty_arrays
    assert_raises(ArgumentError) { HTM::SqlBuilder.sanitize_embedding([]) }
  end

  def test_sanitize_embedding_rejects_sql_in_values
    error = assert_raises(ArgumentError) { HTM::SqlBuilder.sanitize_embedding([0.1, "1}'; DROP TABLE nodes; --"]) }
    assert_match(/index 1/, error.message)
  end

  def test_sanitize_embedding_rejects_nan
    assert_raises(ArgumentError) { HTM::SqlBuilder.sanitize_embedding([Float::NAN]) }
  end

  def test_sanitize_embedding_rejects_more_values_than_the_dimension
    assert_raises(ArgumentError) { HTM::SqlBuilder.sanitize_embedding([0.1, 0.2, 0.3], dimension: 2) }
  end

  def test_sanitize_embedding_rejects_too_many_nonzero_values
    too_many = Array.new(HTM::SqlBuilder::MAX_SPARSE_NONZERO + 1, 0.1)

    error = assert_raises(ArgumentError) { HTM::SqlBuilder.sanitize_embedding(too_many) }
    assert_match(/non-zero values/, error.message)
  end

  def test_sanitize_embedding_allows_the_nonzero_limit_exactly
    at_limit = Array.new(HTM::SqlBuilder::MAX_SPARSE_NONZERO, 0.1)

    assert HTM::SqlBuilder.sanitize_embedding(at_limit).start_with?("{1:0.1,")
  end

  # SqlBuilder.parse_embedding

  def test_parse_embedding_restores_zeros_up_to_last_nonzero
    assert_equal [0.5, 0.0, 0.0, -0.25], HTM::SqlBuilder.parse_embedding("{1:0.5,4:-0.25}/#{DIM}")
  end

  def test_parse_embedding_pads_to_requested_length
    assert_equal [0.5, 0.0, 0.0], HTM::SqlBuilder.parse_embedding("{1:0.5}/#{DIM}", length: 3)
  end

  def test_parse_embedding_handles_nil_and_arrays
    assert_nil HTM::SqlBuilder.parse_embedding(nil)
    assert_equal [1.0, 2.0], HTM::SqlBuilder.parse_embedding([1, 2])
  end

  def test_parse_embedding_of_empty_sparsevec
    assert_equal [], HTM::SqlBuilder.parse_embedding("{}/#{DIM}")
  end

  def test_parse_embedding_rejects_other_text
    assert_raises(ArgumentError) { HTM::SqlBuilder.parse_embedding("[0.1,0.2]") }
  end

  def test_sanitize_and_parse_round_trip
    embedding = [0.25, 0.0, -0.5, 0.125]
    literal = HTM::SqlBuilder.sanitize_embedding(embedding)

    assert_equal embedding, HTM::SqlBuilder.parse_embedding(literal, length: embedding.length)
  end

  # Database round trip

  def test_node_stores_and_returns_sparse_embedding
    skip_without_database

    embedding = [0.25, 0.0, -0.5, 0.0]
    node = create_node(embedding)

    stored_type = HTM.db.fetch("SELECT pg_typeof(embedding)::text AS t FROM nodes WHERE id = ?", node.id).first[:t]

    assert_equal "sparsevec", stored_type
    assert_equal embedding, HTM::Models::Node[node.id].embedding
  end

  def test_nearest_neighbors_and_similarity_use_sparsevec
    skip_without_database

    near = create_node([1.0, 0.1, 0.0])
    far  = create_node([0.0, 0.0, 1.0])

    neighbors = HTM::Models::Node.nearest_neighbors(:embedding, [1.0, 0.0, 0.0])
                                 .where(id: [near.id, far.id]).all

    assert_equal [near.id, far.id], neighbors.map(&:id)
    assert_in_delta 1.0, near.similarity_to([1.0, 0.1, 0.0]), 1e-6
    assert_in_delta 0.0, far.similarity_to([1.0, 0.0, 0.0]), 1e-6

    found = far.nearest_neighbors(limit: 5)
    distances = found.map { it.neighbor_distance.to_f }
    refute_includes found.map(&:id), far.id
    assert_equal distances.sort, distances
  end

  private

  def create_node(embedding)
    @nodes ||= []
    node = HTM::Models::Node.create(
      content: "sparse embedding test #{SecureRandom.hex(8)}",
      token_count: 4,
      embedding: HTM::SqlBuilder.sanitize_embedding(embedding),
      embedding_dimension: embedding.length
    )
    @nodes << node
    node
  end
end
