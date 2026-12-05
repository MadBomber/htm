# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'
require 'securerandom'

class GeneratePropositionsJobTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks
    @prefix = "proposition job #{SecureRandom.hex(6)}"
    @robot = HTM::Models::Robot.create(name: "propositions-#{SecureRandom.hex(6)}")
    @source = HTM::Models::Node.create(content: "#{@prefix} source", token_count: 3)
  end

  def teardown
    return unless database_available? && @prefix

    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "#{@prefix}%")).select_map(:id)
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::NodeTag.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    @robot&.destroy
  end

  def test_skips_propositions_already_stored_and_keeps_going
    stored = "#{@prefix} already stored."
    HTM::Models::Node.create(content: stored, token_count: 3)
    fresh = ["#{@prefix} first new.", "#{@prefix} second new."]

    HTM::PropositionService.stub(:extract, [stored, fresh[0], fresh[0], fresh[1]]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    end

    fresh.each do |text|
      nodes = HTM::Models::Node.where(content: text).all
      assert_equal 1, nodes.size, "expected one node for #{text}"
      assert_equal [@source.id], derived_from(nodes.first)
    end
    assert_equal 1, HTM::Models::Node.where(content: stored).count
  end

  def test_revives_a_proposition_deleted_with_its_old_chunk
    text = "#{@prefix} revived."
    old_source = HTM::Models::Node.create(content: "#{@prefix} old chunk", token_count: 3)
    old = HTM::Models::Node.create(content: text, token_count: 3, metadata: { is_proposition: true })
    HTM::Models::NodeLink.link(from: old.id, to: old_source.id, kind: 'derived_from')
    old.soft_delete!

    HTM::PropositionService.stub(:extract, [text]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    end

    old = HTM::Models::Node[old.id]
    refute_nil old, "the proposition should be active again"
    assert_equal [@source.id], derived_from(old), "relinked to the new source only"
  end

  private

  def derived_from(node)
    HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: node.id).select_map(:to_node_id)
  end
end
