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

  # HTM::SearchFilters

  def test_no_filters_leave_only_the_namespace
    filters = HTM::SearchFilters.none

    assert_equal ["namespace = 'default'"], filters.conditions
    assert_equal "AND n.namespace = 'default'", filters.and_sql(table_alias: 'n')
    assert_equal "occurred_at", filters.time_column
  end

  def test_event_axis_matches_spans_that_overlap_the_timeframe
    skip_without_database
    range = Time.utc(2026, 1, 1)..Time.utc(2026, 2, 1)

    conditions = HTM::SearchFilters.build(timeframe: range, metadata: { 'a' => 1 }).conditions(table_alias: 'n')

    assert_equal 3, conditions.size
    assert_includes conditions.first, "n.occurred_at <= '2026-02-01T00:00:00Z'"
    assert_includes conditions.first, "COALESCE(n.occurred_until, n.occurred_at) >= '2026-01-01T00:00:00Z'"
    assert_match(/n\.metadata @>/, conditions[1])
  end

  def test_recorded_axis_reads_created_at
    skip_without_database
    range = Time.utc(2026, 1, 1)..Time.utc(2026, 2, 1)
    filters = HTM::SearchFilters.build(timeframe: range, time_axis: 'recorded')

    assert_match(/n\.created_at/, filters.conditions(table_alias: 'n').first)
    refute_match(/occurred_at/, filters.and_sql(table_alias: 'n'))
    assert_equal "created_at", filters.time_column
  end

  def test_several_ranges_are_ored
    skip_without_database
    ranges = [Time.utc(2026, 1, 1)..Time.utc(2026, 1, 2), Time.utc(2026, 3, 1)..Time.utc(2026, 3, 2)]

    assert_equal 1, HTM::SearchFilters.build(timeframe: ranges).conditions.first.scan(' OR ').size
  end

  def test_as_of_keeps_states_valid_at_that_moment
    skip_without_database
    sql = HTM::SearchFilters.build(as_of: Time.utc(2026, 3, 1)).and_sql(table_alias: 'n')

    assert_includes sql, "COALESCE(n.valid_from, n.occurred_at) <="
    assert_includes sql, "n.valid_until IS NULL OR n.valid_until >"
  end

  def test_unknown_time_axis_is_rejected
    assert_raises(ArgumentError) { HTM::SearchFilters.build(time_axis: :sideways) }
  end

  def test_cache_key_differs_by_axis_and_as_of
    keys = [HTM::SearchFilters.none, HTM::SearchFilters.build(time_axis: :recorded),
            HTM::SearchFilters.build(as_of: Time.utc(2026, 1, 1))].map(&:cache_key)

    assert_equal 3, keys.uniq.size
  end

  # SqlBuilder.vector_search_sql / VectorSearch#fetch_vector_rows

  def test_vector_search_sql_without_filters
    sql = HTM::SqlBuilder.vector_search_sql('{1:1}/3', limit: 5, offset: 2)

    assert_includes sql, "WHERE (embedding IS NOT NULL AND deleted_at IS NULL) ORDER BY embedding <=> '{1:1}/3'::sparsevec, id DESC LIMIT 7"
    assert_includes sql, "LIMIT 5 OFFSET 2\n"
  end

  def test_vector_search_sql_joins_the_filters_with_and
    sql = HTM::SqlBuilder.vector_search_sql('{1:1}/3', ['(x = 1)', '(y = 2)'], limit: 5)

    assert_includes sql, "WHERE (embedding IS NOT NULL AND deleted_at IS NULL AND (x = 1) AND (y = 2)) ORDER BY"
  end

  def test_fetch_vector_rows_is_empty_when_the_embedding_service_returns_nothing
    service = Object.new
    def service.embed(_query) = []

    rows = VectorSearcher.new.fetch_vector_rows(query: 'q', embedding_service: service,
                                                filters: HTM::SearchFilters.none, limit: 5)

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
