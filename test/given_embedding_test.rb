# frozen_string_literal: true

require_relative 'narrowing_test_support'

# embedding_service: of HTM#recall, #facets and #count: a vector the caller has is not made again (#206).
# The embedding model raises in these tests.
class GivenEmbeddingTest < Minitest::Test
  include NarrowingTestSupport
  include ExactNeighbors

  # Gives the vectors of the library and notes what it was asked
  class Vectors
    attr_reader :asked

    def initialize = @asked = []

    def embed_query(text) = NarrowingTestSupport.vector(text).tap { @asked << text }
  end

  def setup
    super
    @vectors = Vectors.new
  end

  def test_a_count_by_meaning_asks_no_model
    assert_raises(HTM::EmbeddingError, ModelAsked) { @htm.facets('amyloid', strategy: :vector) }

    answer = @htm.facets('amyloid', strategy: :vector, by: { metadata: 'kind' }, embedding_service: @vectors)

    assert_equal [3, { 'review' => 2, 'trial' => 1 }], [answer[:total], answer.dig(:metadata, 'kind')]
    assert_equal ['amyloid'], @vectors.asked
  end

  def test_count_takes_it
    assert_equal 3, @htm.count('amyloid', strategy: :vector, embedding_service: @vectors)
  end

  def test_recall_takes_it
    assert_equal %i[dementia diabetes insulin], recalled('amyloid', strategy: :vector, limit: 3, embedding_service: @vectors).sort
    assert_equal %i[dementia diabetes insulin],
                 recalled('amyloid', strategy: :hybrid, sources: %i[vector], limit: 3, embedding_service: @vectors).sort
    assert_equal %i[dementia diabetes insulin],
                 recalled('amyloid', strategy: :vector, with_relevance: true, limit: 3, embedding_service: @vectors).sort
    assert_equal %w[amyloid] * 3, @vectors.asked
  end

  def test_it_is_not_asked_when_nothing_is_searched_by_meaning
    @htm.count('amyloid', embedding_service: @vectors)
    @htm.count(strategy: :vector, embedding_service: @vectors)
    recalled('amyloid', embedding_service: @vectors)

    assert_empty @vectors.asked
  end

  def test_what_cannot_embed_is_refused
    [[1.0, 0.0], 'nomic'].each do |given|
      assert_raises(HTM::ValidationError) { @htm.facets('amyloid', strategy: :vector, embedding_service: given) }
      assert_raises(HTM::ValidationError) { @htm.recall('amyloid', strategy: :vector, embedding_service: given) }
    end
  end

  def test_the_recall_log_does_not_name_it
    query = HTM::RecallQuery.build('amyloid', strategy: :vector, embedding_service: @vectors)

    assert_empty query.log_filters
  end
end
