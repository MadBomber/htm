# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'job_rerun_support'

# A second run of GenerateTagsJob: what the model answered is not asked again,
# unless somebody asks for it on purpose
class JobRerunTagsTest < Minitest::Test
  include JobRerunSupport

  def test_a_tagged_node_is_not_tagged_again
    tag_with { [tag('a')] }

    2.times { JOBS::GenerateTagsJob.perform(node_id: @source.id) }

    assert_equal 1, @calls.size
    assert_equal [tag('a')], @source.tag_names
  end

  def test_manual_tags_do_not_stand_for_extracted_ones
    HTM::Models::NodeTag.link_names(node_id: @source.id, names: [tag('manual')])
    tag_with { [tag('a')] }

    JOBS::GenerateTagsJob.perform(node_id: @source.id)

    assert_equal [tag('a'), tag('manual')], @source.tag_names.sort
  end

  # `htm tags rebuild` deletes every tag, then runs the job for every node
  def test_a_node_whose_tags_were_deleted_is_tagged_afresh
    tag_with { [tag('a')] }
    JOBS::GenerateTagsJob.perform(node_id: @source.id)
    HTM::Models::NodeTag.where(node_id: @source.id).delete

    JOBS::GenerateTagsJob.perform(node_id: @source.id)

    assert_equal 2, @calls.size
    assert_equal [tag('a')], @source.tag_names
  end

  def test_a_queue_does_not_ask_again_about_a_node_with_no_tags
    tag_with { ['NONE'] }

    2.times { JOBS::Runner.run('GenerateTagsJob', { 'node_id' => @source.id }) }

    assert_equal 1, @calls.size
    assert_equal ['tags'], stamps(@source)
    JOBS::GenerateTagsJob.perform(node_id: @source.id)

    assert_equal 2, @calls.size, 'performed on purpose, it asks again'
  end

  def test_a_failed_call_leaves_no_stamp
    tag_with { raise 'offline' }

    assert_raises(HTM::TagError) { JOBS::GenerateTagsJob.perform(node_id: @source.id) }
    refute HTM::EnrichmentStamp.on?(@source.refresh, :tags)
  end

  # The survivor of a merge keeps its own text, so its own stamps still hold
  # and those of the node folded into it are not taken over
  def test_a_merge_leaves_the_survivors_stamps_as_they_were
    keep, drop = %w[keep drop].map { create_node(it) }
    HTM::EnrichmentStamp.mark(keep.id, :propositions)
    HTM::EnrichmentStamp.mark(drop.id, :tags)

    HTM::NodeMerge.fold(keep, [drop])

    assert_equal ['propositions'], stamps(keep)
  end
end
