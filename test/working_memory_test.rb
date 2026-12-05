# frozen_string_literal: true

require "test_helper"

class WorkingMemoryTest < Minitest::Test
  def setup
    @wm = HTM::WorkingMemory.new(max_tokens: 1000)
  end

  def test_initialization
    assert_equal 1000, @wm.max_tokens
    assert_equal 0, @wm.node_count
    assert_equal 0, @wm.token_count
  end

  def test_add_node
    @wm.add("node1", "test content", token_count: 10)

    assert_equal 1, @wm.node_count
    assert_equal 10, @wm.token_count
  end

  def test_add_multiple_nodes
    @wm.add("node1", "content 1", token_count: 10)
    @wm.add("node2", "content 2", token_count: 20)
    @wm.add("node3", "content 3", token_count: 30)

    assert_equal 3, @wm.node_count
    assert_equal 60, @wm.token_count
  end

  def test_remove_node
    @wm.add("node1", "test content", token_count: 10)
    @wm.remove("node1")

    assert_equal 0, @wm.node_count
    assert_equal 0, @wm.token_count
  end

  def test_has_space_true
    @wm.add("node1", "content", token_count: 500)

    assert @wm.has_space?(400)
  end

  def test_has_space_false
    @wm.add("node1", "content", token_count: 800)

    refute @wm.has_space?(300)
  end

  def test_has_space_exactly_full
    @wm.add("node1", "content", token_count: 900)

    assert @wm.has_space?(100)
    refute @wm.has_space?(101)
  end

  def test_utilization_percentage
    @wm.add("node1", "content", token_count: 250)

    assert_equal 25.0, @wm.utilization_percentage
  end

  def test_utilization_percentage_empty
    assert_equal 0.0, @wm.utilization_percentage
  end

  def test_evict_to_make_space
    @wm.add("node1", "content 1", token_count: 300, access_count: 1)
    @wm.add("node2", "content 2", token_count: 300, access_count: 5)
    @wm.add("node3", "content 3", token_count: 300, access_count: 2)

    # Need to evict to make space for 200 tokens
    evicted = @wm.evict_to_make_space(200)

    assert evicted.any?
    assert @wm.has_space?(200)
  end

  def test_evict_prefers_low_access_count
    # Add high access node first
    @wm.add("node1", "content 1", token_count: 300, access_count: 100)
    sleep 0.01  # Ensure time difference
    # Add low access node second (more recent but much lower access count)
    @wm.add("node2", "content 2", token_count: 300, access_count: 1)

    evicted = @wm.evict_to_make_space(200)

    # Combined LFU + LRU score: the rarely used node goes, the hot one stays
    assert_equal(["node2"], evicted.map { it[:key] })
    assert @wm.has_space?(200), "Expected space for 200 tokens after eviction"
  end

  def test_evict_prefers_least_recently_accessed_at_equal_access_count
    two_hours_ago = Time.now - 7200
    @wm.add_entry("stale", HTM::WorkingMemory::Entry.new(value: "content 1", token_count: 300, access_count: 3,
                                                         last_accessed: two_hours_ago, added_at: two_hours_ago,
                                                         origin: :local))
    @wm.add("fresh", "content 2", token_count: 300, access_count: 3)

    evicted = @wm.evict_to_make_space(200)

    assert_equal(["stale"], evicted.map { it[:key] })
  end

  def test_assemble_context_recent
    @wm.add("node1", "first", token_count: 10)
    sleep 0.01
    @wm.add("node2", "second", token_count: 10)
    sleep 0.01
    @wm.add("node3", "third", token_count: 10)

    context = @wm.assemble_context(strategy: :recent)

    assert_includes context, "third"
    assert_includes context, "second"
    assert_includes context, "first"
  end

  def test_assemble_context_frequent
    @wm.add("node1", "low access", token_count: 10, access_count: 1)
    @wm.add("node2", "high access", token_count: 10, access_count: 100)
    @wm.add("node3", "medium access", token_count: 10, access_count: 10)

    context = @wm.assemble_context(strategy: :frequent)

    # High access content should appear first
    high_pos = context.index("high access")
    low_pos = context.index("low access")
    assert high_pos < low_pos
  end

  def test_assemble_context_balanced
    @wm.add("node1", "content 1", token_count: 10, access_count: 5)
    @wm.add("node2", "content 2", token_count: 10, access_count: 5)

    context = @wm.assemble_context(strategy: :balanced)

    assert_includes context, "content 1"
    assert_includes context, "content 2"
  end

  def test_assemble_context_unknown_strategy
    @wm.add("node1", "content", token_count: 10)

    assert_raises(ArgumentError) do
      @wm.assemble_context(strategy: :unknown)
    end
  end

  def test_assemble_context_respects_token_limit
    @wm.add("node1", "first content", token_count: 400)
    @wm.add("node2", "second content", token_count: 400)
    @wm.add("node3", "third content", token_count: 400)

    # With max_tokens: 500, only ~1 node should fit
    context = @wm.assemble_context(strategy: :recent, max_tokens: 500)

    # Should only include the most recent that fits
    parts = context.split("\n\n")
    assert parts.size <= 2
  end

  def test_assemble_context_returns_defensive_copy
    @wm.add("node1", "original content", token_count: 10, access_count: 5)

    # Get context (internally uses nodes)
    @wm.assemble_context(strategy: :recent)

    # The working memory state should still be intact
    assert_equal 1, @wm.node_count
    assert_equal 10, @wm.token_count
  end

  def test_add_entry_with_recalled_entry
    row = { 'content' => "recalled content", 'token_count' => 10, 'access_count' => 5, 'last_accessed' => nil }
    # A String key: Integer keys are node ids, labeled from the database
    @wm.add_entry("recalled", HTM::WorkingMemory::Entry.recalled(row))

    assert_equal 1, @wm.node_count
    assert_equal 10, @wm.token_count
    assert_equal "recalled content", @wm.assemble_context(strategy: :recent)
  end

  # ========================================
  # Entry
  # ========================================

  def test_entry_recalled_coerces_string_counts_and_parses_last_accessed
    entry = HTM::WorkingMemory::Entry.recalled(
      'content' => "fact", 'token_count' => "12", 'access_count' => nil, 'last_accessed' => "2026-01-02 03:04:05 UTC"
    )

    assert_equal 12, entry.token_count
    assert_equal 0, entry.access_count
    assert_equal Time.utc(2026, 1, 2, 3, 4, 5), entry.last_accessed
    assert_equal :recall, entry.origin
  end

  def test_entry_recalled_without_last_accessed_uses_now
    entry = HTM::WorkingMemory::Entry.recalled('content' => "fact", 'token_count' => 1)

    assert_in_delta Time.now, entry.last_accessed, 5
  end

  def test_entry_recency_decays_with_age
    now   = Time.now
    fresh = build_entry(last_accessed: now)
    stale = build_entry(last_accessed: now - 3600)

    assert_in_delta 1.0, fresh.recency(now), 0.001
    assert_in_delta 0.5, stale.recency(now), 0.001
  end

  def test_entry_age_falls_back_to_added_at
    now   = Time.now
    entry = build_entry(last_accessed: nil, added_at: now - 60)

    assert_in_delta 60, entry.age(now), 0.001
  end

  def test_entry_frequency_treats_nil_as_zero
    assert_equal 0, build_entry(access_count: nil).frequency
  end

  def test_entry_balanced_rank_orders_frequent_recent_first
    now      = Time.now
    frequent = build_entry(access_count: 50, last_accessed: now)
    rare     = build_entry(access_count: 1, last_accessed: now)

    assert_operator frequent.balanced_rank(now), :<, rare.balanced_rank(now)
  end

  # ========================================
  # Store and helpers
  # ========================================

  def test_store_evict_stops_once_enough_tokens_are_freed
    store = HTM::WorkingMemory::Store.new
    now   = Time.now
    store.put(:a, build_entry(value: "a", token_count: 100, access_count: 1, last_accessed: now))
    store.put(:b, build_entry(value: "b", token_count: 100, access_count: 9, last_accessed: now))

    evicted = store.evict(50, now)

    assert_equal 1, evicted.size
    assert_includes %w[a b], evicted.first[:value]

    assert_equal 1, store.size
  end

  def test_store_ordered_recent_is_most_recent_first
    store = HTM::WorkingMemory::Store.new
    store.put(:a, build_entry(value: "a"))
    store.put(:b, build_entry(value: "b"))
    store.put(:a, build_entry(value: "a2"))

    assert_equal %w[a2 b], store.ordered(:recent).map(&:value)
  end

  def test_store_ordered_rejects_unknown_strategy
    assert_raises(ArgumentError) { HTM::WorkingMemory::Store.new.ordered(:bogus) }
  end

  def test_count_to_reach_takes_counts_until_target_met
    assert_equal 2, HTM::WorkingMemory.count_to_reach([30, 30, 30], 50)
    assert_equal 0, HTM::WorkingMemory.count_to_reach([30], 0)
    assert_equal 2, HTM::WorkingMemory.count_to_reach([30, 30], 500)
  end

  def test_fit_to_budget_stops_at_first_entry_over_budget
    entries = [build_entry(value: "a", token_count: 40), build_entry(value: "b", token_count: 40),
               build_entry(value: "c", token_count: 10)]

    assert_equal %w[a b], HTM::WorkingMemory.fit_to_budget(entries, 85)
  end

  def test_node_count
    assert_equal 0, @wm.node_count

    @wm.add("node1", "content 1", token_count: 10)
    assert_equal 1, @wm.node_count

    @wm.add("node2", "content 2", token_count: 10)
    assert_equal 2, @wm.node_count

    @wm.remove("node1")
    assert_equal 1, @wm.node_count
  end

  def test_overwrite_existing_key
    @wm.add("node1", "original", token_count: 10)
    @wm.add("node1", "updated", token_count: 20)

    assert_equal 1, @wm.node_count
    assert_equal 20, @wm.token_count
  end

  def test_empty_eviction
    evicted = @wm.evict_to_make_space(100)

    assert_equal [], evicted
  end

  def test_eviction_returns_content
    @wm.add("node1", "evicted content", token_count: 500)

    evicted = @wm.evict_to_make_space(600)

    assert_equal 1, evicted.size
    assert_equal "node1", evicted.first[:key]
    assert_equal "evicted content", evicted.first[:value]
  end

  def test_add_from_sync_shares_key_with_local_add
    id = 987_654_321_042 # no such node, so the context carries no knowledge label
    @wm.add_from_sync(id:, content: "shared fact", token_count: 5, created_at: Time.now)
    @wm.add(id, "shared fact", token_count: 5)

    assert_equal 1, @wm.node_count
    assert_equal 5, @wm.token_count
    assert_equal "shared fact", @wm.assemble_context(strategy: :recent)
  end

  def test_local_add_is_not_duplicated_by_sync
    @wm.add(42, "shared fact", token_count: 5)
    @wm.add_from_sync(id: 42, content: "shared fact", token_count: 5, created_at: Time.now)

    assert_equal 1, @wm.node_count
  end

  def test_remove_from_sync_removes_locally_added_node
    @wm.add(7, "local fact", token_count: 5)
    @wm.remove_from_sync(7)

    assert_equal 0, @wm.node_count
  end

  def test_remove_removes_synced_node
    @wm.add_from_sync(id: 7, content: "synced fact", token_count: 5, created_at: Time.now)
    @wm.remove(7)

    assert_equal 0, @wm.node_count
  end

  private

  def build_entry(value: "v", token_count: 1, access_count: 0, last_accessed: Time.now, added_at: Time.now)
    HTM::WorkingMemory::Entry.new(value:, token_count:, access_count:, last_accessed:, added_at:, origin: :local)
  end
end
