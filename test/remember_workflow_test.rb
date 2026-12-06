# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

# HTM::Workflows::RememberWorkflow
class RememberWorkflowTest < Minitest::Test
  Workflow = HTM::Workflows::RememberWorkflow

  def test_with_context_adds_every_value
    result = Workflow.with_context(SimpleFlow::Result.new({}), { node_id: 7, is_new: true })

    assert_equal 7, result.context[:node_id]
    assert result.context[:is_new]
  end

  def test_node_state_from_reads_context_and_value
    result = Workflow.with_context(SimpleFlow::Result.new({ content: 'text', robot_id: 3 }),
                                   { node_id: 7, is_new: false, token_count: 2, robot_node: nil })
    state = Workflow::NodeState.from(result)

    assert_equal 7, state.node_id
    refute state.is_new
    assert_equal 'text', state.content
    assert_equal [], state.tags
    assert_equal({}, state.metadata)
    assert_equal 3, state.robot_id
  end

  def test_passthrough_runs_the_action_and_keeps_the_value
    seen = []
    step = Workflow.passthrough { seen << it.node_id }
    input = Workflow.with_context(SimpleFlow::Result.new({ content: 'x' }), { node_id: 9 })

    output = step.call(input)

    assert_equal [9], seen
    assert_equal({ content: 'x' }, output.value)
    assert output.continue?
  end

  def test_pipeline_steps_depend_on_save_node
    steps = Workflow.pipeline_steps(->(**) { {} })

    assert_equal %i[save_node generate_embedding generate_tags generate_propositions generate_entities finalize], steps.keys
    assert_equal :none, steps[:save_node].last
    assert_equal %i[generate_embedding generate_tags generate_propositions generate_entities], steps[:finalize].last
  end

  def test_call_saves_tags_and_loads_working_memory
    skip_without_database
    configure_htm_with_mocks
    htm = HTM.new(robot_name: "Workflow Robot #{SecureRandom.hex(4)}", working_memory_size: 128_000)

    node_id = Workflow.new(htm, concurrency: :threads)
                      .call(content: "Workflow memory #{SecureRandom.hex(8)}", tags: ['workflow:test'])

    assert HTM::Models::Node[node_id]
    assert_includes htm.long_term_memory.node_topics(node_id), 'workflow:test'
    assert_equal 1, htm.working_memory.node_count
  ensure
    HTM::Models::Node.dataset.unfiltered.where(id: node_id).delete if node_id
  end
end
