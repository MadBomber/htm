# frozen_string_literal: true

require_relative 'test_helper'

# HTM::QueryCache, its stores and its key normalizer, without a database
class QueryCacheTest < Minitest::Test
  def test_fetch_counts_a_miss_then_a_hit
    cache = HTM::QueryCache.new(size: 10, ttl: 60)
    calls = 0

    2.times { assert_equal :value, cache.fetch(:search, 'q', 5) { calls += 1 and :value } }

    assert_equal 1, calls
    assert_equal({ hits: 1, misses: 1, hit_rate: 50.0, size: 1 }, cache.stats)
  end

  def test_different_arguments_are_different_entries
    cache = HTM::QueryCache.new(size: 10, ttl: 60)

    cache.fetch(:search, 'a', 5) { 1 }
    cache.fetch(:search, 'b', 5) { 2 }

    assert_equal 2, cache.stats[:misses]
    assert_equal 2, cache.stats[:size]
  end

  def test_invalidate_methods_drops_only_those_methods
    cache = HTM::QueryCache.new(size: 10, ttl: 60)
    cache.fetch(:search, 'a', 5) { 1 }
    cache.fetch(:search, 'b', 5) { 2 }
    cache.fetch(:tags, 'a', 5) { 3 }

    assert_equal 2, cache.invalidate_methods!(:search, :hybrid)
    assert_equal 1, cache.stats[:size]
    assert_equal 0, cache.invalidate_methods!(:search)
  end

  def test_clear_empties_the_cache
    cache = HTM::QueryCache.new(size: 10, ttl: 60)
    cache.fetch(:search, 'a', 5) { 1 }

    cache.clear!

    assert_equal 0, cache.stats[:size]
    assert_equal 0, cache.invalidate_methods!(:search)
  end

  def test_disabled_cache_always_yields_and_keeps_no_stats
    cache = HTM::QueryCache.new(size: 0)
    calls = 0

    2.times { cache.fetch(:search, 'q', 5) { calls += 1 } }

    assert_equal 2, calls
    refute cache.enabled?
    assert_nil cache.stats
    assert_equal 0, cache.invalidate_methods!(:search)
    assert_nil cache.clear!
  end

  def test_falsy_values_are_not_cached
    cache = HTM::QueryCache.new(size: 10, ttl: 60)
    calls = 0

    2.times { cache.fetch(:search, 'q', 5) { calls += 1 and nil } }

    assert_equal 2, calls
  end

  # KeyNormalizer

  def normalize(arg) = HTM::QueryCache::KeyNormalizer.normalize(arg)

  def test_normalizes_scalars_with_their_type
    assert_equal 'nil', normalize(nil)
    assert_equal 'Integer:1', normalize(1)
    assert_equal 'Float:1.5', normalize(1.5)
    assert_equal 'String:a', normalize('a')
    assert_equal 'Symbol:a', normalize(:a)
    assert_equal 'Bool:true', normalize(true)
    assert_equal 'Date:2026-01-02', normalize(Date.new(2026, 1, 2))
    assert_equal "Time:#{Time.at(5).to_i}", normalize(Time.at(5))
  end

  def test_normalizes_containers_recursively
    assert_equal 'Range:Integer:1-Integer:3', normalize(1..3)
    assert_equal 'Array:[String:a,nil]', normalize(['a', nil])
    assert_equal 'Hash:{Symbol:a=>Integer:1,String:b=>Integer:2}', normalize({ 'b' => 2, a: 1 })
  end

  def test_unknown_objects_use_their_identity_not_to_s
    object = Object.new
    def object.to_s = 'same'

    assert_equal "Object##{object.object_id}", normalize(object)
  end
end
