# frozen_string_literal: true

require_relative 'test_helper'

# HTM::TagScope and the parts of HTM::SearchFilters that take a filter off again
class TagScopeTest < Minitest::Test
  def test_no_tags_filter_nothing
    [HTM::TagScope.build, HTM::TagScope.build(tags: []), HTM::TagScope.build(tags: nil, tag_match: nil)].each do |scope|
      assert_predicate scope, :none?
      assert_empty scope.conditions('n.id')
    end
  end

  def test_any_is_one_requirement_and_all_is_one_each
    assert_equal [%w[a b]], HTM::TagScope.build(tags: %w[a b a]).groups
    assert_equal [%w[a], %w[b]], HTM::TagScope.build(tags: %w[a b], tag_match: 'all').groups
    assert_raises(HTM::ValidationError) { HTM::TagScope.build(tags: %w[a], tag_match: :most) }
  end

  def test_a_condition_names_the_tag_and_what_is_under_it
    skip_without_database
    condition = HTM::TagScope.build(tags: ["it's"]).conditions('n.id').first

    assert_match(/\An\.id IN \(SELECT/, condition)
    assert_includes condition, "ft.name = 'it''s'"
    assert_includes condition, "starts_with(ft.name, 'it''s' || ':')"
    assert_includes condition, "ft.namespace = 'default'"
  end

  def test_one_filter_can_be_taken_off
    range   = Time.utc(2026, 1, 1)..Time.utc(2026, 2, 1)
    filters = HTM::SearchFilters.build(tags: %w[a], timeframe: range, metadata: { 'kind' => 'x', year: 1 }, entity_type: 'person')

    assert_predicate filters.without(:tags).tag_scope, :none?
    assert_nil filters.without(:time).timeframe
    assert_predicate filters.without(:entity_type).entity_scope, :none?
    assert_equal %w[person], filters.without(:entities).entity_scope.types
    assert_equal({ year: 1 }, filters.without_metadata(:kind).metadata)
    assert_equal({ 'kind' => 'x' }, filters.without_metadata('year').metadata)
    assert_equal range, filters.without(:tags).timeframe
    assert_raises(KeyError) { filters.without(:colour) }
  end
end
