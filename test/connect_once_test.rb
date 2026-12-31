# frozen_string_literal: true

require 'test_helper'
require 'async'

# Threads and fibers that need the database at the same moment share one
# connection pool: with two, HTM's models could use another one than HTM.db,
# and what they write would be outside of HTM.db's transactions
class ConnectOnceTest < Minitest::Test
  # A copy, so the connection of the other tests is left alone
  def setup
    @opened = opened = []
    @config = HTM::SequelConfig.clone
    @config.instance_variable_set(:@db, nil)
    @config.define_singleton_method(:connect) do |_settings|
      sleep 0.05
      Object.new.tap { opened << it }
    end
  end

  def test_threads_that_come_together_share_a_connection
    got = Array.new(4) { Thread.new { @config.establish_connection!(load_models: false) } }.map(&:value)

    assert_equal [1, @opened * 4], [@opened.size, got]
  end

  def test_fibers_that_come_together_share_a_connection
    got = Sync { |task| Array.new(4) { task.async { @config.establish_connection!(load_models: false) } }.map(&:wait) }

    assert_equal [1, @opened * 4], [@opened.size, got]
  end

  def test_a_connection_that_failed_is_tried_again
    @config.define_singleton_method(:connect) { |_settings| raise Sequel::DatabaseConnectionError, 'refused' }
    2.times { assert_raises(Sequel::DatabaseConnectionError) { @config.establish_connection!(load_models: false) } }
  end
end
