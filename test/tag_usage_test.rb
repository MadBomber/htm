# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

# Which existing tags are shown to the tag extractor (HTM::TagUsage)
class TagUsageTest < Minitest::Test
  USAGE = HTM::TagUsage

  def setup
    skip_without_database
    @prefix = "usage#{SecureRandom.hex(4)}"
  end

  def teardown
    reset_htm_configuration
  end

  def test_a_tag_on_more_than_the_share_of_nodes_is_left_out
    in_a_store_of(40, 'everywhere' => 9, 'often' => 10, 'rare' => 1) do
      assert_equal %w[everywhere rare], sampled(max_share: 0.2), 'a tag on 9 nodes is under the minimum'
      assert_equal %w[everywhere often rare], sampled(max_share: 0.25), 'a tag on exactly the share is kept'
    end
  end

  def test_a_share_of_one_leaves_nothing_out
    in_a_store_of(12, 'everywhere' => 12) do
      assert_equal %w[everywhere], sampled(max_share: 1.0)
      assert_empty sampled(max_share: 0.99)
    end
  end

  def test_deleted_links_and_nodes_do_not_count
    in_a_store_of(20, 'everywhere' => 11) do |ids|
      HTM.db[:node_tags].where(node_id: ids[-1]).update(deleted_at: Time.now)

      assert_empty sampled(max_share: 0.2), 'ten active uses are left'
      HTM.db[:nodes].where(id: ids[-2]).update(deleted_at: Time.now)

      assert_equal %w[everywhere], sampled(max_share: 0.2), 'nine active uses are left'
    end
  end

  def test_without_overused_keeps_the_order_of_the_other_names
    in_a_store_of(20, 'everywhere' => 20, 'rare' => 1, 'seldom' => 2) do
      names = %w[seldom everywhere rare].map { "#{@prefix}:#{it}" }

      assert_equal [names[0], names[2]], USAGE.without_overused(names, max_share: 0.2)
      assert_equal names, USAGE.without_overused(names, max_share: 1.0)
      assert_empty USAGE.without_overused([], max_share: 0.2)
    end
  end

  def test_the_tagging_job_offers_the_sample_and_accepts_no_tags
    offered = nil
    HTM.configure { |config| config.tag_extractor = ->(_text, existing) { (offered = existing) && 'NONE' } }

    in_a_store_of(20, 'everywhere' => 20, 'rare' => 1) do |ids|
      tags = HTM::Models::NodeTag.where(node_id: ids.last)
      before = tags.count
      HTM::Jobs::GenerateTagsJob.perform(node_id: ids.last)

      assert_includes offered, "#{@prefix}:rare"
      refute_includes offered, "#{@prefix}:everywhere"
      assert_equal before, tags.count, 'no tag was added'
    end
  end

  def test_the_share_is_a_setting_between_zero_and_one
    assert_in_delta 0.2, HTM::Config.new.tag_max_sample_share
    config = HTM::Config.new
    config.tag.max_sample_share = 1.5

    assert_raises(Anyway::Config::ValidationError) { config.validate_tag_sample_share }
  end

  private

  # Runs the block with only +count+ nodes in the store, the last of them
  # linked to each tag as many times as +uses+ says; everything is rolled back
  #
  # @yieldparam ids [Array<Integer>] the nodes' ids
  def in_a_store_of(count, uses)
    HTM.db.transaction(rollback: :always) do
      HTM.db[:nodes].update(deleted_at: Time.now)
      ids = stored_nodes(count)
      uses.each { |name, times| tag_nodes(ids.last(times), name) }
      yield ids
    end
  end

  def stored_nodes(count) = Array.new(count) { HTM::Models::Node.create(content: "#{@prefix} node #{it}", token_count: 3).id }

  def tag_nodes(ids, name)
    tag_id = HTM::Models::Tag.create(name: "#{@prefix}:#{name}").id
    HTM.db[:node_tags].import(%i[node_id tag_id], ids.product([tag_id]))
  end

  # The sampled names of this test's tags, without their prefix
  def sampled(max_share:)
    USAGE.sample_names(max_share:).filter_map { it.delete_prefix("#{@prefix}:") if it.start_with?(@prefix) }.sort
  end
end
