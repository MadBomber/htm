# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'job_rerun_support'

# The backends without a queue: remember never raises because a model is down
class JobLocalBackendsTest < Minitest::Test
  include JobRerunSupport

  def test_remember_does_not_raise_when_every_model_is_down
    down = ->(*) { raise 'offline' }
    HTM.configure do |config|
      config.embedding_generator = config.tag_extractor = config.proposition_extractor = config.entity_extractor = down
      config.proposition.enabled = config.entity.enabled = true
    end
    htm = HTM.new(robot_name: @prefix)

    %i[inline thread fiber].each do |backend|
      HTM.config.job.backend = backend

      node_id = in_threads { htm.remember("#{@prefix} said with #{backend}") }

      assert_kind_of Integer, node_id
    end
    workflow = HTM::Workflows::RememberWorkflow.new(htm)

    assert_kind_of Integer, workflow.call(content: "#{@prefix} said in a workflow")
  end

  private

  # The block's value, once the threads it started have ended
  def in_threads
    before = Thread.list
    yield.tap { (Thread.list - before).each { |thread| thread.join(5) } }
  end
end
