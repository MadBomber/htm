# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'minitest/mock'

# HTM::Jobs::GenerateEntitiesJob, and the places that enqueue it
class GenerateEntitiesJobTest < Minitest::Test
  include EntityTestSupport

  def setup
    super
    return unless @marker

    HTM::EntityService.reset_circuit_breaker!
    @robot = HTM::Models::Robot.create(name: "entities-#{@marker}")
  end

  def teardown
    HTM::EntityService.reset_circuit_breaker!
    super
    @robot&.destroy
  end

  # perform

  def test_links_the_extracted_entities_to_the_node
    memory = node('Dr. Chen left Acme for Globex')
    extract(person('Dr. Chen', 'Alice Chen'), organization('Globex'))

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)

    assert_equal [named('Alice Chen'), named('Globex')], memory.entities.map(&:name)
    assert_equal [[0, 8]], offsets(memory, 'Dr. Chen')
    assert_equal ['Dr. Chen'], HTM::Models::Entity.lookup(named('Alice Chen')).aliases
  end

  def test_running_twice_stores_each_mention_once
    memory = node('Globex signed')
    extract(organization('Globex'))

    2.times { HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id) }

    assert_equal 1, HTM::Models::NodeEntity.where(node_id: memory.id).count
  end

  def test_the_extractor_sees_the_known_entities
    mention(node('Alice Chen spoke'), entity('Alice Chen'))
    entity('Nobody Mentioned')
    seen = nil
    HTM.configure { |config| config.entity_extractor = ->(_text, existing) { (seen = existing) && [] } }

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: node('Anything').id)

    assert_includes seen.fetch('person'), named('Alice Chen')
    refute_includes seen.fetch('person'), named('Nobody Mentioned')
  end

  def test_existing_entities_honors_the_context_limit
    mention(node('Alice Chen spoke'), entity('Alice Chen'))
    mention(node('Bob Ruiz spoke'), entity('Bob Ruiz'))
    HTM.configure { |config| config.entity.context_limit = 1 }

    assert_equal 1, HTM::Jobs::GenerateEntitiesJob.existing_entities.fetch('person').size
  end

  def test_a_missing_node_is_skipped
    HTM.logger.stub(:warn, nil) do
      assert_nil HTM::Jobs::GenerateEntitiesJob.perform(node_id: -1)
    end
  end

  def test_an_extraction_failure_is_logged_not_raised
    memory = node('Globex signed')
    logged = []
    HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { 'not json at all' } }

    HTM.logger.stub(:error, ->(message) { logged << message }) do
      HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)
    end

    assert_match(/GenerateEntitiesJob: Failed for node #{memory.id}/, logged.last)
    assert_empty memory.entities
  end

  def test_an_open_circuit_is_logged_not_raised
    memory = node('Globex signed')
    logged = []
    open_circuit = ->(*, **) { raise HTM::CircuitBreakerOpenError, 'open' }

    HTM::EntityService.stub(:extract, open_circuit) do
      HTM.logger.stub(:warn, ->(message) { logged << message }) do
        HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)
      end
    end

    assert_match(/Circuit breaker open for node #{memory.id}/, logged.last)
  end

  def test_telemetry_records_the_call_under_the_entities_job
    counted = []
    counter = Object.new
    counter.define_singleton_method(:add) { |_count, attributes:| counted << attributes }
    extract(organization('Globex'))

    HTM::Telemetry.stub(:job_counter, counter) do
      HTM::Jobs::GenerateEntitiesJob.perform(node_id: node('Globex signed').id)
    end

    assert_equal [{ 'job' => 'entities', 'status' => 'success' }], counted
  end

  # examined stamp

  def test_a_node_naming_no_entity_is_stamped_as_examined
    memory = node('Nothing named')
    extract

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)

    assert_empty memory.entities
    refute_nil examined_at(memory)
  end

  def test_a_node_with_mentions_is_stamped_as_examined
    memory = node('Globex signed')
    extract(organization('Globex'))

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)

    refute_nil examined_at(memory)
  end

  def test_the_stamp_leaves_updated_at_alone
    memory = node('Nothing named')
    HTM.db[:nodes].where(id: memory.id).update(updated_at: Time.utc(2020, 1, 1))
    extract

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)

    assert_equal Time.utc(2020, 1, 1), memory.refresh.updated_at.utc
  end

  def test_a_failed_extraction_leaves_no_stamp
    memory = node('Globex signed')
    HTM.configure do |config|
      config.entity_extractor = ->(_text, _existing) { 'not json at all' }
      config.logger = Logger.new(IO::NULL)
    end

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)

    assert_nil examined_at(memory)
  end

  def test_an_open_circuit_leaves_no_stamp
    memory = node('Globex signed')
    HTM.configure { |config| config.logger = Logger.new(IO::NULL) }

    HTM::EntityService.stub(:extract, ->(*, **) { raise HTM::CircuitBreakerOpenError, 'open' }) do
      HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)
      HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)
    end

    assert_nil examined_at(memory)
  end

  def test_a_proposition_is_not_stamped
    source = node('Alice Chen moved')
    fact = proposition('Somebody moved.', source)

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: fact.id)

    assert_nil examined_at(fact)
  end

  # propositions

  def test_a_proposition_gets_no_extraction_call_and_inherits_instead
    alice = entity('Alice Chen')
    source = node('Alice Chen moved')
    mention(source, alice)
    fact = proposition("#{alice.name} moved.", source)

    HTM::EntityService.stub(:extract, ->(*, **) { flunk 'a proposition must not be extracted' }) do
      HTM::Jobs::GenerateEntitiesJob.perform(node_id: fact.id)
    end

    assert_equal [alice.id], fact.entities.map(&:id)
  end

  def test_entities_reach_propositions_that_already_exist
    source = node('Dr. Chen moved')
    fact = proposition("#{named('Alice Chen')} moved to Berlin.", source)
    extract(person('Dr. Chen', 'Alice Chen'))

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: source.id)

    assert_equal [named('Alice Chen')], fact.entities.map(&:name)
  end

  def test_propositions_created_later_take_the_entities_already_there
    alice = entity('Alice Chen')
    source = node('Alice Chen moved')
    mention(source, alice)
    text = "#{alice.name} moved to Berlin."

    HTM::PropositionService.stub(:extract, [text]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: source.id, robot_id: @robot.id)
    end

    assert_equal [alice.id], HTM::Models::Node.first(content: text).entities.map(&:id)
  end

  # enqueueing

  def test_enrichment_enqueues_the_job_only_when_enabled
    enqueued = []
    record = ->(job, **) { enqueued << job }

    HTM::JobAdapter.stub(:enqueue, record) do
      HTM::NodeEnrichment.new(1, robot_id: 1).enrich_new(tags: [])
      HTM.configure { |config| config.entity.enabled = true }
      HTM::NodeEnrichment.new(1, robot_id: 1).enrich_new(tags: [])
    end

    assert_equal 1, enqueued.count(HTM::Jobs::GenerateEntitiesJob)
    assert_equal HTM::Jobs::GenerateEntitiesJob, enqueued.last
  end

  def test_an_enqueue_failure_is_logged_not_raised
    logged = []
    HTM.configure { |config| config.entity.enabled = true }
    failing = ->(job, **) { raise 'backend down' if job == HTM::Jobs::GenerateEntitiesJob }

    HTM::JobAdapter.stub(:enqueue, failing) do
      HTM.logger.stub(:error, ->(message) { logged << message }) do
        HTM::NodeEnrichment.new(7, robot_id: 1).enrich_new(tags: [])
      end
    end

    assert_equal ['Failed to enqueue entities job for node 7: backend down'], logged
  end

  def test_remember_extracts_entities_when_enabled
    HTM.configure { |config| config.entity.enabled = true }
    extract(organization('Globex'))
    htm = HTM.new(robot_name: @robot.name)

    node_id = htm.remember("Globex signed the contract #{@marker}")

    assert_equal [named('Globex')], HTM::Models::Node.first(id: node_id).entities.map(&:name)
  end

  def test_the_remember_workflow_extracts_entities_when_enabled
    HTM.configure { |config| config.entity.enabled = true }
    extract(organization('Globex'))
    workflow = HTM::Workflows::RememberWorkflow.new(HTM.new(robot_name: @robot.name), concurrency: :threads)

    node_id = workflow.call(content: "Globex renewed the contract #{@marker}")

    assert_equal [named('Globex')], HTM::Models::Node.first(id: node_id).entities.map(&:name)
  end

  def test_the_remember_workflow_skips_entities_when_disabled
    extract(organization('Globex'))
    workflow = HTM::Workflows::RememberWorkflow.new(HTM.new(robot_name: @robot.name), concurrency: :threads)

    node_id = workflow.call(content: "Globex paused the contract #{@marker}")

    assert_empty HTM::Models::Node.first(id: node_id).entities
  end

  def test_a_node_remembered_as_extracted_is_extracted_not_inherited
    HTM.configure { |config| config.entity.enabled = true }
    extract(organization('Globex'))

    id = HTM.new(robot_name: @robot.name).remember("Globex signed #{@marker}", status: :extracted)

    assert_equal [named('Globex')], HTM::Models::Node[id].entities.map(&:name)
    refute_nil examined_at(HTM::Models::Node[id])
  end

  def test_a_loaded_file_chunk_is_extracted
    HTM.configure { |config| config.entity.enabled = true }
    extract(organization('Globex'))
    htm = HTM.new(robot_name: @robot.name)

    Dir.mktmpdir do |dir|
      path = File.join(dir, "#{@marker}.md")
      File.write(path, "Globex signed the contract #{@marker}.\n")
      htm.load_file(path)
      chunk = htm.nodes_from_file(path).first

      assert_equal [named('Globex')], chunk.entities.map(&:name)
      refute_nil examined_at(chunk)
    ensure
      htm.unload_file(path)
      HTM::Models::FileSource.where(file_path: File.expand_path(path)).delete
    end
  end

  def test_only_a_proposition_of_the_propositions_job_counts_as_one
    source = node('Globex signed')
    fact = proposition('Globex signed it', source)
    evidenced = node('Globex was told', epistemic_status: 'extracted')
    HTM::Models::NodeLink.link(from: evidenced.id, to: source.id, kind: :derived_from)

    assert_predicate fact, :extracted_proposition?
    refute_predicate evidenced, :extracted_proposition?
    ids = HTM::Models::Node.extracted_propositions.where(id: [source.id, fact.id, evidenced.id]).select_map(:id)

    assert_equal [fact.id], ids
    assert_equal [evidenced.id], HTM::Admin::EntityCommands.nodes_awaiting_entities.where(id: [fact.id, evidenced.id]).select_map(:id)
    assert_equal [source.id, evidenced.id].sort,
                 HTM::Models::Node.not_extracted_propositions.where(id: [source.id, fact.id, evidenced.id]).select_map(:id).sort
  end

  # relationships

  def test_a_node_that_gained_mentions_gets_entity_edges
    earlier = node('Globex opened an office')
    mention(earlier, entity('Globex', type: 'organization'))
    memory = node('Globex signed')
    extract(organization('Globex'))

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)

    assert_equal ['entity_cooccurrence'],
                 HTM::Models::NodeRelationship.where(source_id: memory.id, target_id: earlier.id).select_map(:origin)
  end

  def test_a_node_without_mentions_queues_no_relationships
    memory = node('Nothing named here')
    extract

    assert_empty(enqueued { HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id) })
  end

  def test_a_proposition_that_inherits_mentions_gets_its_relationships_queued
    source = node('Globex signed the contract')
    mention(source, entity('Globex', type: 'organization'), surface_text: 'Globex')
    fact = proposition('Globex signed a contract', source)
    bare = proposition('A contract was signed', source)

    jobs = enqueued do
      HTM::Jobs::GenerateEntitiesJob.perform(node_id: fact.id)
      HTM::Jobs::GenerateEntitiesJob.perform(node_id: bare.id)
    end

    assert_equal [[HTM::Jobs::GenerateRelationshipsJob, { node_id: fact.id }]], jobs
  end

  # rebuild

  def test_rebuild_replaces_the_mentions_of_a_node
    memory = node('Dr. Chen left Acme for Globex')
    extract(person('Dr. Chen', 'Alice Chen'), organization('Acme'))
    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)
    extract(organization('Globex'))

    count = HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)

    assert_equal 1, count
    assert_equal [named('Globex')], memory.entities.map(&:name)
    refute_nil HTM::Models::Entity.lookup(named('Acme'), type: :organization)
  end

  def test_rebuild_refreshes_the_examined_stamp
    memory = node('Nothing named')
    extract
    HTM::EnrichmentStamp.mark(memory.id, :entities, now: Time.utc(2020, 1, 1))

    assert_equal 0, HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)
    assert_operator Time.iso8601(examined_at(memory)), :>, Time.utc(2026, 1, 1)
  end

  def test_rebuild_stamps_a_node_never_examined
    memory = node('Globex signed')
    extract(organization('Globex'))

    HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)

    refute_nil examined_at(memory)
  end

  def test_a_failed_rebuild_keeps_the_earlier_stamp
    memory = node('Globex signed')
    HTM::EnrichmentStamp.mark(memory.id, :entities, now: Time.utc(2020, 1, 1))
    HTM.configure do |config|
      config.entity_extractor = ->(_text, _existing) { 'not json at all' }
      config.logger = Logger.new(IO::NULL)
    end

    assert_nil HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)
    assert_equal '2020-01-01T00:00:00.000000Z', examined_at(memory)
  end

  def test_rebuild_keeps_the_mentions_when_extraction_fails
    memory = node('Globex signed')
    extract(organization('Globex'))
    HTM::Jobs::GenerateEntitiesJob.perform(node_id: memory.id)
    HTM.configure do |config|
      config.entity_extractor = ->(_text, _existing) { 'not json at all' }
      config.logger = Logger.new(IO::NULL)
    end

    assert_nil HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)
    assert_equal [named('Globex')], memory.entities.map(&:name)
  end

  def test_rebuild_keeps_the_mentions_when_the_circuit_is_open
    memory = node('Globex signed')
    mention(memory, entity('Globex', type: 'organization'))
    HTM.configure { |config| config.logger = Logger.new(IO::NULL) }

    rebuilt = HTM::EntityService.stub(:extract, ->(*, **) { raise HTM::CircuitBreakerOpenError, 'open' }) do
      HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id)
    end

    assert_nil rebuilt
    assert_equal 1, HTM::Models::NodeEntity.for_node(memory.id).count
  end

  def test_rebuild_lets_the_propositions_of_a_source_inherit_afresh
    source = node('Acme and Globex signed')
    fact = proposition('Acme and Globex signed a contract', source)
    extract(organization('Acme'), organization('Globex'))
    HTM::Jobs::GenerateEntitiesJob.perform(node_id: source.id)
    extract(organization('Globex'))

    HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: source.id)

    assert_equal [named('Globex')], fact.entities.map(&:name)
  end

  def test_rebuild_of_a_proposition_inherits_again_without_an_extraction_call
    source = node('Globex signed')
    globex = entity('Globex', type: 'organization')
    mention(source, globex, surface_text: 'Globex')
    fact = proposition('Globex signed a contract', source)
    mention(fact, entity('Stale Corp', type: 'organization'))
    extract(organization('Never Asked'))

    count = HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: fact.id)

    assert_equal 1, count
    assert_equal [globex.id], fact.entities.map(&:id)
    assert_nil HTM::Models::Entity.lookup(named('Never Asked'), type: :organization)
  end

  def test_rebuild_of_a_missing_node_does_nothing
    HTM.configure { |config| config.logger = Logger.new(IO::NULL) }

    assert_nil HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: 0)
  end

  def test_rebuild_refreshes_the_relationships
    memory = node('Globex signed')
    extract(organization('Globex'))

    jobs = enqueued { HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: memory.id) }

    assert_equal [[HTM::Jobs::GenerateRelationshipsJob, { node_id: memory.id }]], jobs
  end

  private

  # The jobs the block enqueues, as [class, params], without running them
  def enqueued(&)
    jobs = []
    HTM::JobAdapter.stub(:enqueue, ->(job, **params) { jobs << [job, params] }, &)
    jobs
  end

  # Stub the configured extractor to return +mentions+
  def extract(*mentions)
    HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { mentions } }
  end

  # When entity extraction examined +node+, nil when it never did
  def examined_at(node) = node.refresh.metadata.to_h.dig('enrichment', 'entities')

  def person(text, name) = { text:, type: 'person', canonical_name: named(name) }

  def organization(name) = { text: name, type: 'organization', canonical_name: named(name) }

  def offsets(node, surface_text)
    HTM::Models::NodeEntity.where(node_id: node.id, surface_text:).select_map(%i[start_offset end_offset])
  end
end
