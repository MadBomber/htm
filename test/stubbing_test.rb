# frozen_string_literal: true

require 'namespace_test_support'
require 'minitest/mock'

# An application stubs HTM in its own tests. Minitest puts the original
# method back under an alias, and a wrapper that is prepended to the same
# class would then call itself. Each method is stubbed, then called for real.
class StubbingTest < Minitest::Test
  include NamespaceTestSupport

  JOBS = HTM::Jobs

  def test_jobs
    HTM.config.entity_extractor = ->(_text, _known) { [] }
    HTM.config.proposition_extractor = ->(_text) { [] }
    robot_id = @acme.htm.robot_id
    [
      [JOBS::GenerateEmbeddingJob, :perform, { node_id: @acme.own.id }],
      [JOBS::GenerateTagsJob, :perform, { node_id: @acme.own.id }],
      [JOBS::GenerateTagsJob, :perform_once, { node_id: @acme.own.id }],
      [JOBS::GenerateEntitiesJob, :perform, { node_id: @acme.own.id }],
      [JOBS::GenerateEntitiesJob, :rebuild, { node_id: @acme.own.id }],
      [JOBS::GeneratePropositionsJob, :perform, { node_id: @acme.own.id, robot_id: }],
      [JOBS::GenerateRelationshipsJob, :perform, { node_id: @acme.own.id }],
      [JOBS::GenerateEmbeddingsBatchJob, :perform, { node_ids: @acme.ids }],
      [JOBS::GenerateTagsBatchJob, :perform, { node_ids: @acme.ids }]
    ].each { |job, name, arguments| assert_restored(job, name, **arguments) }
  end

  def test_an_instance_of_htm
    htm = @acme.htm

    assert_only_acme(assert_restored(htm, :recall, TOPIC, raw: true))
    assert_equal @acme.common.id, assert_restored(htm, :remember, SHARED)
    assert_equal 'talk-1', assert_restored(htm, :session_nodes, 'talk-1').first.session_id
  end

  def test_long_term_memory
    ltm = @acme.htm.long_term_memory

    assert_only_acme(assert_restored(ltm, :search_fulltext, query: TOPIC, limit: 50))
    assert_operator assert_restored(ltm, :stats)[:total_nodes], :<=, @acme.ids.size
  end

  def test_working_memory_and_a_robot_group
    group = HTM::RobotGroup.new(name: "stub-#{@run}", active: ['stub-a'], namespace: @acme.name)
    assert_kind_of Hash, assert_restored(group, :status)
    assert_kind_of String, assert_restored(@acme.htm.working_memory, :assemble_context, strategy: :recent)
  ensure
    group&.shutdown
  end

  def test_loaded_objects
    tag = in_acme { HTM::Models::Tag.first(name: 'database:postgresql') }

    assert_only_acme(assert_restored(@acme.own, :nearest_neighbors, limit: 5).to_a)
    assert_equal @acme.entity_ids.sort, assert_restored(@acme.own, :entities).map(&:id).sort
    assert_only_acme(assert_restored(@acme.person, :nodes).all)
    tag.soft_delete!
    assert assert_restored(tag, :restore!)
    assert assert_restored(@acme.own, :soft_delete!)
    assert assert_restored(@acme.own, :restore!)
  end

  def test_a_robot_team_and_the_workflow
    htm  = @acme.htm
    team = HTM::Robots.team_classes.each_value.first.new(htm:)

    assert_kind_of Integer, assert_restored(team, :pending_count)
    assert_kind_of Integer, assert_restored(HTM::Workflows::RememberWorkflow.new(htm), :call, content: 'By the workflow')
  end

  # Tools that stub a method for every instance alias it in the class itself
  def test_methods_stubbed_in_the_class
    [[HTM, @acme.htm, :session_nodes, ['talk-1']],
     [HTM::Models::Node, @acme.own, :entities, []]].each do |klass, object, name, arguments|
      stubbed_in_class(klass, name) { assert_equal :stubbed, object.public_send(name, *arguments) }

      assert_only_acme(object.public_send(name, *arguments).to_a)
    end
  end

  private

  # @return [Object] what the real method returns once a stub is gone
  def assert_restored(object, name, *, **)
    object.stub(name, :stubbed) { assert_equal :stubbed, object.public_send(name, *, **), name }
    object.public_send(name, *, **)
  end

  def stubbed_in_class(klass, name)
    klass.class_eval do
      alias_method :original_for_stub, name
      define_method(name) { |*, **| :stubbed }
    end
    yield
  ensure
    klass.class_eval do
      undef_method name
      alias_method name, :original_for_stub
      undef_method :original_for_stub
    end
  end
end
