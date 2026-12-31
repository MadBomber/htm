# frozen_string_literal: true

require "test_helper"

# Threads that store the same thing at the same time. Each test fails, most
# runs in several threads, when a row is looked for and then created without
# HTM::CreationLock.
class ConcurrentWritesTest < Minitest::Test
  THREADS = 3
  ROUNDS  = 12

  def setup
    skip_without_database
    configure_htm_with_mocks
    @marker = SecureRandom.hex(6)
    @ltm    = HTM::LongTermMemory.new(HTM::Database.default_config, cache_size: 0)
    @robots = Array.new(THREADS) { @ltm.register_robot("concurrent-#{@marker}-#{it}") }
  end

  def teardown
    return unless @marker

    HTM.db[:nodes].where(Sequel.like(:content, "%#{@marker}%")).delete
    HTM.db[:tags].where(Sequel.like(:name, "concurrent:x#{@marker}%")).delete
    HTM.db[:robots].where(Sequel.like(:name, "%#{@marker}%")).delete
  end

  def test_one_robot_storing_the_same_content
    each_round do |round|
      results = at_once { @ltm.add(content: "same #{@marker} #{round}", robot_id: @robots.first) }

      assert_equal 1, results.map { it[:node_id] }.uniq.size
      assert_equal(1, results.count { it[:is_new] })
      assert_equal THREADS, link(results.first[:node_id], @robots.first)[:remember_count]
    end
  end

  def test_several_robots_storing_the_same_content
    each_round do |round|
      results = at_once { @ltm.add(content: "shared #{@marker} #{round}", robot_id: @robots[it]) }

      assert_equal 1, results.map { it[:node_id] }.uniq.size
      @robots.each { |robot| refute_nil link(results.first[:node_id], robot) }
    end
  end

  def test_tagging_with_the_same_new_tag
    nodes = Array.new(THREADS) { @ltm.add(content: "tagged #{@marker} #{it}", robot_id: @robots.first)[:node_id] }
    each_round do |round|
      name = "concurrent:x#{@marker}-#{round}"
      at_once { HTM::Models::NodeTag.link_names(node_id: nodes[it], names: [name]) }

      tag = HTM.db[:tags].where(name:).select_map(:id)

      assert_equal 1, tag.size
      assert_equal THREADS, HTM.db[:node_tags].where(tag_id: tag).count
    end
  end

  def test_linking_the_same_node_and_tag
    node = @ltm.add(content: "linked #{@marker}", robot_id: @robots.first)[:node_id]
    each_round do |round|
      tag_id = HTM::Models::Tag.find_or_create_by_name("concurrent:x#{@marker}-#{round}").id
      links  = at_once { HTM::Models::NodeTag.link(node_id: node, tag_id:).id }

      assert_equal 1, links.uniq.size
    end
  end

  def test_registering_the_same_new_robot
    each_round do |round|
      assert_equal 1, at_once { @ltm.register_robot("new-#{@marker}-#{round}") }.uniq.size
    end
  end

  def test_a_deleted_tag_is_restored_not_created_again
    tag = HTM::Models::Tag.find_or_create_by_name("concurrent:x#{@marker}")
    tag.soft_delete!

    assert_equal tag.id, HTM::Models::Tag.find_or_create_by_name(tag.name).id
    assert_equal 1, HTM::Models::Tag.where(name: tag.name).count
  end

  private

  def each_round(&) = ROUNDS.times(&)

  # Runs the block in THREADS threads that start together; the first error is raised
  def at_once
    start = Queue.new
    threads = Array.new(THREADS) do |index|
      Thread.new do
        Thread.current.report_on_exception = false
        start.pop
        yield index
      end
    end
    THREADS.times { start << true }
    threads.map(&:value)
  end

  def link(node_id, robot_id) = HTM.db[:robot_nodes].first(node_id:, robot_id:)
end
