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
    assert_equal 'String:"a"', normalize('a')
    assert_equal 'Symbol::a', normalize(:a)
    assert_equal 'Bool:true', normalize(true)
    assert_equal 'Date:2026-01-02', normalize(Date.new(2026, 1, 2))
    assert_equal "Time:#{Time.at(5).to_i}", normalize(Time.at(5))
  end

  def test_normalizes_containers_recursively
    assert_equal 'Range:Integer:1-Integer:3', normalize(1..3)
    assert_equal 'Array:[String:"a",nil]', normalize(['a', nil])
    assert_equal 'Hash:{Symbol::a=>Integer:1,String:"b"=>Integer:2}', normalize({ 'b' => 2, a: 1 })
  end

  def test_text_cannot_pass_for_the_structure_around_it
    [[['A,String:B'], %w[A B]], [['A","B'], %w[A B]], [['A\\'], ['A\\\\']], [{ 'a=>1' => 2 }, { 'a' => '1=>2' }],
     [{ a: '1,Symbol::b=>2' }, { a: '1', b: '2' }], [['nil'], [nil]], [:'a,b', %i[a b]], [1..2, 1...2]].each do |one, other|
      refute_equal normalize(one), normalize(other), one.inspect
    end
  end

  def test_unknown_objects_use_their_identity_not_to_s
    object = Object.new
    def object.to_s = 'same'

    assert_equal "Object##{object.object_id}", normalize(object)
  end

  def test_an_invalidation_reaches_the_other_caches_of_the_process
    caches = Array.new(2) { HTM::QueryCache.new(size: 10, ttl: 60) }
    caches.each do |cache|
      cache.fetch(:search, 'q', 5) { :old }
      cache.fetch(:tags, 'q', 5) { :old }
    end

    caches.first.invalidate_methods!(:search)

    assert_equal(%i[new new], caches.map { |cache| cache.fetch(:search, 'q', 5) { :new } })
    assert_equal(%i[old old], caches.map { |cache| cache.fetch(:tags, 'q', 5) { :new } })

    caches.first.clear!

    assert_equal :new, caches.last.fetch(:tags, 'q', 5) { :new }
  end

  def test_a_result_computed_before_an_invalidation_is_not_used_after_it
    cache = HTM::QueryCache.new(size: 10, ttl: 60)
    cache.fetch(:search, 'q', 5) { cache.invalidate_methods!(:search) and :stale }

    assert_equal :fresh, cache.fetch(:search, 'q', 5) { :fresh }
  end

  def test_invalidation_counts_only_keys_still_cached
    cache = HTM::QueryCache.new(size: 3, ttl: 60)
    10.times { |i| cache.fetch(:search, i, 5) { i } }

    assert_equal 3, cache.invalidate_methods!(:search)
  end

  def test_searches_cached_before_a_job_are_not_used_after_it
    cache = HTM::QueryCache.new(size: 10, ttl: 60)
    job   = Class.new { def self.perform = raise('stored something, then failed') }

    %i[search fulltext hybrid].each do |method|
      cache.fetch(method, 'q', 5) { :old }
      HTM::JobAdapter::Job.new(job_class: job, params: {}).run('Test')

      assert_equal :new, cache.fetch(method, 'q', 5) { :new }
    end
  end
end
