# frozen_string_literal: true

require_relative 'test_helper'

# The filter and query builders the vector, fulltext and hybrid searches share,
# and the checks SqlBuilder.validate_embedding! is made of.
class SearchFiltersTest < Minitest::Test
  # VectorSearch alone, without a LongTermMemory around it
  class VectorSearcher
    include HTM::LongTermMemory::VectorSearch

    public :fetch_vector_rows
  end

  # SqlBuilder.filter_conditions / and_filter_conditions

  def test_no_filters_give_no_conditions
    assert_equal [], HTM::SqlBuilder.filter_conditions(nil, {})
    assert_equal [], HTM::SqlBuilder.filter_conditions(nil, nil)
    assert_equal "", HTM::SqlBuilder.and_filter_conditions(nil, {})
  end

  def test_timeframe_and_metadata_conditions_in_order
    skip_without_database
    range = Time.utc(2026, 1, 1)..Time.utc(2026, 2, 1)

    conditions = HTM::SqlBuilder.filter_conditions(range, { 'a' => 1 }, table_alias: 'n')

    assert_equal 2, conditions.size
    assert_match(/\An\.created_at BETWEEN|\A\(n\.created_at BETWEEN/, conditions.first)
    assert_match(/n\.metadata @>/, conditions.last)
    assert_equal "AND #{conditions.join(' AND ')}",
                 HTM::SqlBuilder.and_filter_conditions(range, { 'a' => 1 }, table_alias: 'n')
  end

  # SqlBuilder.vector_search_sql / VectorSearch#fetch_vector_rows

  def test_vector_search_sql_without_filters
    sql = HTM::SqlBuilder.vector_search_sql

    assert_includes sql, "WHERE embedding IS NOT NULL AND deleted_at IS NULL\n"
    assert_equal 3, sql.count('?'), 'binds the embedding twice and the limit'
  end

  def test_vector_search_sql_joins_the_filters_with_and
    sql = HTM::SqlBuilder.vector_search_sql(['(x = 1)', '(y = 2)'])

    assert_includes sql, "WHERE embedding IS NOT NULL AND deleted_at IS NULL AND (x = 1) AND (y = 2)\n"
  end

  def test_fetch_vector_rows_is_empty_when_the_embedding_service_returns_nothing
    service = Object.new
    def service.embed(_query) = []

    rows = VectorSearcher.new.fetch_vector_rows(query: 'q', embedding_service: service,
                                                timeframe: nil, metadata: {}, limit: 5)

    assert_equal [], rows
  end

  # SqlBuilder.validate_embedding! parts

  def test_validate_embedding_shape
    assert_raises(ArgumentError) { HTM::SqlBuilder.validate_embedding_shape!('x', 4) }
    assert_raises(ArgumentError) { HTM::SqlBuilder.validate_embedding_shape!([], 4) }
    assert_raises(ArgumentError) { HTM::SqlBuilder.validate_embedding_shape!([1, 2, 3], 2) }
    assert_nil HTM::SqlBuilder.validate_embedding_shape!([1, 2], 2)
  end

  def test_validate_embedding_values_names_the_bad_indexes
    error = assert_raises(ArgumentError) do
      HTM::SqlBuilder.validate_embedding_values!([0.1, 'x', Float::NAN, 0.2])
    end

    assert_includes error.message, 'index 1: "x"'
    assert_includes error.message, 'index 2: NaN'
    assert_nil HTM::SqlBuilder.validate_embedding_values!([0.1, 2])
  end

  def test_validate_embedding_sparsity
    limit = HTM::SqlBuilder::MAX_SPARSE_NONZERO

    assert_nil HTM::SqlBuilder.validate_embedding_sparsity!(Array.new(limit, 0.1) + [0.0])
    assert_raises(ArgumentError) { HTM::SqlBuilder.validate_embedding_sparsity!(Array.new(limit + 1, 0.1)) }
  end

  def test_finite_number
    assert HTM::SqlBuilder.finite_number?(1)
    assert HTM::SqlBuilder.finite_number?(0.5)
    refute HTM::SqlBuilder.finite_number?(Float::INFINITY)
    refute HTM::SqlBuilder.finite_number?('1')
    refute HTM::SqlBuilder.finite_number?(nil)
  end
end
