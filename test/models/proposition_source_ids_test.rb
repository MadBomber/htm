# frozen_string_literal: true

require_relative '../test_helper'
require 'securerandom'

# Node.proposition_source_ids (derived_from links), used by the enrich and purge commands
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
    proposition('fact one', source)
    proposition('fact two', source)

    assert_equal 1, HTM::Models::Node.proposition_source_ids.count(source.id)
  end

  def test_returns_integers
    source = node('source')
    proposition('fact', source)

    assert_includes HTM::Models::Node.proposition_source_ids, source.id
  end

  def test_ignores_links_from_plain_nodes
    source = node('source')
    plain = node('plain')
    HTM::Models::NodeLink.link(from: plain.id, to: source.id, kind: 'derived_from')

    refute_includes HTM::Models::Node.proposition_source_ids, source.id
  end

  private

  def proposition(content, source)
    node(content, epistemic_status: 'extracted').tap do |fact|
      HTM::Models::NodeLink.link(from: fact.id, to: source.id, kind: 'derived_from')
    end
  end

  def node(content, **columns)
    HTM::Models::Node.create(content: "#{content} #{SecureRandom.hex(8)}", token_count: 2, **columns).tap { @nodes << it }
  end
end
