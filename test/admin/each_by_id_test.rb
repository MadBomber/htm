# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'securerandom'

# HTM::Admin.each_by_id against the database: the enrich commands fill in the
# column their dataset filters on, and each record must commit on its own.
class EachByIdTest < Minitest::Test
  PREFIX = 'eachbyidtest'

  def setup
    skip_without_database
    configure_htm_with_mocks
    @ids = Array.new(7) { HTM::Models::Node.create(content: "#{PREFIX} #{SecureRandom.hex(8)}", token_count: 2).id }
  end

  def teardown
    return unless database_available?

    HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "#{PREFIX}%")).delete
  end

  def test_visits_every_row_while_the_block_removes_it_from_the_dataset
    seen = []

    HTM::Admin.each_by_id(HTM::Models::Node.where(id: @ids, token_count: 2), batch_size: 2) do |node|
      seen << node.id
      node.update(token_count: 3)
    end

    assert_equal @ids, seen
  end

  def test_yields_outside_any_transaction
    in_transaction = []

    HTM::Admin.each_by_id(HTM::Models::Node.where(id: @ids), batch_size: 3) do |_node|
      in_transaction << HTM::Models::Node.db.in_transaction?
    end

    assert_equal [false] * 7, in_transaction
  end
end
