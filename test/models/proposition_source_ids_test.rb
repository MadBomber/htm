# frozen_string_literal: true

require_relative '../test_helper'
require 'securerandom'

# Node.proposition_source_ids, used by the enrich and purge commands
class PropositionSourceIdsTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks
    @nodes = []
  end

  def teardown
    return unless database_available?

    HTM::Models::Node.dataset.unfiltered.where(id: @nodes.map(&:id)).delete
  end

  def test_lists_each_source_once
    source = node('source')
    node('fact one', 'is_proposition' => true, 'source_node_id' => source.id)
    node('fact two', 'is_proposition' => true, 'source_node_id' => source.id)

    assert_equal 1, HTM::Models::Node.proposition_source_ids.count(source.id)
  end

  def test_returns_integers
    source = node('source')
    node('fact', 'is_proposition' => true, 'source_node_id' => source.id)

    assert_includes HTM::Models::Node.proposition_source_ids, source.id
  end

  def test_ignores_propositions_without_a_source_and_plain_nodes_with_one
    plain = node('plain', 'source_node_id' => 999_999_001)
    node('orphan fact', 'is_proposition' => true)

    ids = HTM::Models::Node.proposition_source_ids

    refute_includes ids, 999_999_001
    refute_includes ids, plain.id
  end

  def test_admin_commands_share_it
    source = node('source')
    node('fact', 'is_proposition' => true, 'source_node_id' => source.id)
    require 'htm/admin'

    assert_includes HTM::Admin::EnrichCommands.proposition_source_ids, source.id
    refute_includes HTM::Admin::DatabaseCommands.missing_proposition_source_ids, source.id
  end

  private

  def node(content, metadata = {})
    HTM::Models::Node.create(content: "#{content} #{SecureRandom.hex(8)}", token_count: 2, metadata:).tap { @nodes << it }
  end
end
