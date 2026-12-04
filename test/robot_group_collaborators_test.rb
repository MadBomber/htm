# frozen_string_literal: true

require "test_helper"

# Unit tests, without a database or LISTEN connection, for the pieces
# RobotGroup and WorkingMemoryChannel delegate to.
class RobotGroupCollaboratorsTest < Minitest::Test
  FakeRobot = Data.define(:robot_id, :working_memory)

  # Membership stand-in for CacheSync: returns members other than the origin
  class FakeMembers
    def initialize(robots) = @robots = robots
    def others(robot_id) = @robots.reject { it.robot_id == robot_id }
  end

  def setup
    @memories = Array.new(3) { HTM::WorkingMemory.new(max_tokens: 100) }
    robots    = @memories.each_with_index.map { |memory, index| FakeRobot.new(robot_id: index + 1, working_memory: memory) }
    @sync     = HTM::RobotGroup::CacheSync.new(FakeMembers.new(robots))
  end

  # ========================================
  # CacheSync
  # ========================================

  def test_evicted_removes_node_from_everyone_but_origin
    @memories.each { it.add(7, "fact", token_count: 2) }

    @sync.handle(:evicted, 7, 1)

    assert_equal [1, 0, 0], @memories.map(&:node_count)
    assert_equal 1, @sync.stats[:evictions_synced]
  end

  def test_cleared_clears_everyone_but_origin
    @memories.each { it.add(7, "fact", token_count: 2) }

    @sync.handle(:cleared, nil, 2)

    assert_equal [0, 1, 0], @memories.map(&:node_count)
  end

  def test_unknown_event_is_ignored
    @sync.handle(:renamed, 7, 1)

    assert_equal({ nodes_synced: 0, evictions_synced: 0 }, @sync.stats)
  end

  def test_stats_returns_a_copy
    @sync.stats[:nodes_synced] = 99

    assert_equal 0, @sync.stats[:nodes_synced]
  end

  def test_sync_attributes
    node = Struct.new(:id, :content, :token_count, :created_at).new(3, "c", nil, Time.at(0))

    assert_equal({ id: 3, content: "c", token_count: 0, created_at: Time.at(0) },
                 HTM::RobotGroup::CacheSync.sync_attributes(node))
  end

  # ========================================
  # TransferOptions
  # ========================================

  def test_transfer_options
    keywords = HTM::RobotGroup.instance_method(:transfer_working_memory).parameters.select { it.first == :key }

    assert_equal [%i[key clear_source]], keywords
    refute HTM::RobotGroup::TransferOptions.new(clear_source: false).clear_source
  end

  # ========================================
  # WorkingMemoryChannel::Subscribers
  # ========================================

  def test_subscribers_dispatch_decodes_and_counts
    subscribers = HTM::WorkingMemoryChannel::Subscribers.new
    received    = []
    subscribers.add(->(*args) { received << args })

    subscribers.dispatch('{"event":"added","node_id":5,"robot_id":9}')

    assert_equal [[:added, 5, 9]], received
    assert_equal 1, subscribers.received
  end

  def test_subscribers_ignore_malformed_payload
    subscribers = HTM::WorkingMemoryChannel::Subscribers.new
    subscribers.add(->(*) { flunk "callback should not run" })

    subscribers.dispatch("not json")

    assert_equal 0, subscribers.received
  end

  def test_stop_thread_sets_flag_and_stops_thread
    thread = Thread.new { sleep 0.01 until Thread.current[HTM::WorkingMemoryChannel::STOP_KEY] }

    HTM::WorkingMemoryChannel.stop_thread(thread)

    refute thread.alive?
  end
end
