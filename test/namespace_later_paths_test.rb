# frozen_string_literal: true

require 'namespace_test_support'
require 'timeout'

# Forgetting with propositions, the fuzzy search index and retried jobs: two
# namespaces with the same memory, and links between them that no code makes.
class NamespaceLaterPathsTest < Minitest::Test
  include NamespaceTestSupport

  JOBS    = HTM::Jobs
  FACT    = 'Alice Chen administers the PostgreSQL servers'
  OFFLINE = HTM::CircuitBreakerOpenError

  def setup
    super
    return unless @acme

    reset_breakers
    @facts = [@acme, @beta].to_h { [it, proposition(it, FACT, it.own)] }
  end

  # Some of these tests make a service fail
  def teardown
    super
    reset_breakers
  end

  # ---- forgetting ----

  def test_ids_of_another_namespace_are_not_forgotten
    ids = [@beta.own.id, @facts[@beta].id]
    in_acme do
      assert_empty HTM::Forgetting.soft(ids).all
      assert_empty HTM::Forgetting.permanent(ids).all
      assert_empty HTM::Forgetting.candidates(ids).all
      assert_empty HTM::Forgetting.deleted_with(ids.first)
      refute HTM::Forgetting.live?(ids.first)
      assert_nil HTM::Forgetting.while_live(ids.first) { flunk 'ran for a foreign node' }
      assert_equal 0, HTM::Forgetting.uncount_statements(ids, 1)
    end
    assert_equal [nil, nil], deleted_at(*ids)
  end

  def test_forgetting_takes_no_proposition_of_another_namespace_along
    derive(@facts[@beta], @acme.own)
    before = row(@facts[@beta])

    assert_equal([@facts[@acme].id], in_acme { HTM::Forgetting.candidates([@acme.own.id]).select_map(:id) })
    @acme.htm.forget(@acme.own.id)
    refute_nil deleted_at(@facts[@acme].id).first
    @acme.htm.restore(@acme.own.id)
    assert_equal [nil], deleted_at(@facts[@acme].id)
    assert_equal before, row(@facts[@beta])
  end

  def test_deleting_for_good_changes_no_count_elsewhere
    derive(@facts[@beta], @acme.own)
    HTM.db[:nodes].where(id: @facts[@beta].id).update(restated_count: 2)
    before = row(@facts[@beta])

    @acme.htm.forget(@acme.own.id, soft: false, confirm: :confirmed)

    assert_empty HTM.db[:nodes].where(id: [@acme.own.id, @facts[@acme].id]).all
    assert_equal before, row(@facts[@beta])
  end

  def test_a_source_in_another_namespace_supports_nothing
    derive(@facts[@acme], @beta.own)
    @acme.htm.forget(@acme.own.id)

    refute_nil deleted_at(@facts[@acme].id).first
  end

  def test_a_memory_merged_into_a_foreign_one_is_gone
    merge_into(@acme.own, @beta.common)
    @acme.htm.forget(@acme.own.id)

    refute(in_acme { HTM::Forgetting.live?(@acme.own.id) })
    assert_nil HTM::Jobs::GeneratePropositionsJob.perform(node_id: @acme.own.id, robot_id: @acme.htm.robot_id)
  end

  def test_links_are_not_handed_over_to_another_namespace
    HTM.db[:nodes].where(id: @facts[@acme].id).update(restated_count: 5)
    merge_into(@acme.own, @beta.common)
    @acme.htm.forget(@acme.own.id, soft: false, confirm: :confirmed)

    assert_equal [nil], deleted_at(@facts[@acme].id)
    assert_empty HTM.db[:node_links].where(from_node_id: @facts[@acme].id).all
    assert_no_crossing
  end

  def test_a_purge_covers_one_namespace
    [@acme, @beta].each { |world| world.htm.forget(world.own.id) }
    later  = Time.now + 60
    before = [@beta.own, @facts[@beta]].map { row(it) }

    # own, its proposition and the superseded memory
    assert_equal(3, in_acme { HTM::Models::Node.purge_deleted(older_than: later) })
    assert_equal 0, @acme.htm.purge_deleted(older_than: later, confirm: :confirmed)
    assert_equal(before, [@beta.own, @facts[@beta]].map { row(it) })
    @beta.htm.restore(@beta.own.id)
    assert_equal [nil, nil], deleted_at(@beta.own.id, @facts[@beta].id)
  end

  def test_unloading_a_chunk_leaves_the_other_namespace_alone
    assert_equal(0, in_acme { HTM::Models::Node.soft_delete_chunks([@beta.own.id]) })
    assert_equal [nil, nil], deleted_at(@beta.own.id, @facts[@beta].id)
  end

  # ---- storing the same text ----

  def test_a_forgotten_text_is_reused_in_its_own_namespace
    [@acme, @beta].each { |world| world.htm.forget(world.own.id) }
    text   = "PostgreSQL password of the #{@acme.secret}"
    theirs = remembered(@beta.htm, text)
    before = HTM.db[:nodes].where(namespace: @beta.name).select_order_map(%i[id restated_count deleted_at])

    assert_equal @acme.own.id, @acme.htm.remember(text)
    refute_equal @acme.own.id, theirs
    assert_equal before, HTM.db[:nodes].where(namespace: @beta.name).select_order_map(%i[id restated_count deleted_at])
  end

  def test_storing_a_text_does_not_wait_for_another_namespace
    hash = @acme.own.content_hash
    found = in_acme do
      HTM.db.transaction do
        HTM::CreationLock.hold(:node, hash) { reusable_from_another_connection(@beta, hash) }
      end
    end

    assert_equal :none, found
  end

  # ---- fuzzy search ----

  def test_fuzzy_matches_are_of_one_namespace
    [@acme, @beta].each do |world|
      world.htm.remember("The lantern on the pier of the #{world.secret}")
      world.htm.remember("The lantern on the pier of the #{world.secret}. #{'Lantern oil and wicks. ' * 120}")
    end
    HTM.config.search.disabled_sources = %i[tags vector entities]
    %i[fulltext hybrid].product([1, 2, 50]).each do |strategy, limit|
      rows = @acme.htm.recall('lanterm', strategy:, limit:, raw: true)

      assert_only_acme(refute_none(rows), "#{strategy} #{limit}")
      assert_operator rows.size, :>=, [limit, 2].min, strategy
    end
  end

  # ---- jobs run by a queue, and run again ----

  # Whatever starts a job, called for a node of acme from outside any
  # namespace, may send no statement that is limited to the default one
  def test_every_entry_point_of_every_job_runs_in_the_namespace_of_its_node
    reply_unless(-> { false })
    refute_empty job_classes
    job_classes.each do |job|
      entries_of(job).each do |entry|
        id = in_acme { HTM::Models::Node.create(content: "#{job} #{entry} for Bob Stone").id }
        statements = logged { job.public_send(entry, **arguments(job.method(entry), id)) }.grep(/namespace"?\)? (=|IN) /)

        refute_empty statements.grep(/'#{@acme.name}'/), "#{job}.#{entry}"
        assert_empty statements.grep_v(/'#{@acme.name}'/), "#{job}.#{entry}"
      end
    end
  end

  def test_a_retried_job_works_in_the_namespace_of_its_node
    before = beta_rows
    fresh  = unfinished_node
    down   = true
    reply_unless(-> { down })
    runs = { GenerateEmbeddingJob: { node_id: fresh }, GenerateTagsJob: { node_id: fresh }, GenerateEntitiesJob: { node_id: fresh },
             GeneratePropositionsJob: { node_id: fresh, robot_id: @acme.htm.robot_id } }

    runs.each { |job, params| assert_raises(HTM::Error, job) { queued(job, params) } }
    down = false
    2.times { runs.each { |job, params| queued(job, params) } }

    assert_worked_on fresh
    assert_equal before, beta_rows
    assert_empty HTM.db[:nodes].where(namespace: 'default', content: 'Bob Stone paints old lighthouses every single summer').all
    assert_no_crossing
  end

  def test_a_batch_that_fails_in_one_namespace_goes_on_in_the_next
    ids = [@acme, @beta].map { |world| HTM.with_namespace(world.name) { HTM::Models::Node.create(content: "untagged in #{world.name}").id } }
    HTM.config.tag_extractor = lambda do |text, _known|
      raise IOError, 'connection reset' if text.include?(@acme.name)

      ['database:mysql']
    end

    assert_raises(HTM::TagError) { queued(:GenerateTagsBatchJob, { node_ids: ids }) }
    tagged = ids.map { HTM.db[:node_tags].where(node_id: it).count }

    assert_equal [0, 1], tagged
    assert_equal @beta.name, HTM.db[:tags].where(name: 'database:mysql', namespace: [@acme.name, @beta.name]).get(:namespace)
  end

  def test_the_propositions_of_another_namespace_are_not_enriched_again
    derive(@facts[@beta], @acme.own)
    unfinished = in_acme { JOBS::GeneratePropositionsJob.send(:unfinished, @acme.own.id) }

    refute_includes unfinished, @facts[@beta].id
    in_acme { HTM::TagPropagation.to_propositions(@acme.own.id) }
    assert_empty HTM.db[:node_tags].where(node_id: @facts[@beta].id).all
  end

  def test_no_stamp_is_written_on_a_foreign_node
    before = row(@beta.own)
    in_acme do
      assert_equal 0, HTM::EnrichmentStamp.mark(@beta.own.id, :tags)
      assert_equal 0, HTM::EnrichmentStamp.clear(@beta.own.id, :embedding)
      assert_equal 0, HTM::TagPropagation.stamp(@beta.own.id, HTM::Models::Node.where(id: @beta.own.id).select(:id))
    end
    assert_equal before, row(@beta.own)
  end

  private

  def reset_breakers
    [HTM::EmbeddingService, HTM::TagService, HTM::PropositionService, HTM::EntityService].each(&:reset_circuit_breaker!)
  end

  def refute_none(answer) = answer.tap { refute_empty it }

  def row(node) = HTM.db[:nodes].first(id: node.id)

  def deleted_at(*ids) = ids.map { HTM.db[:nodes].where(id: it).get(:deleted_at) }

  def beta_rows = HTM.db[:nodes].where(namespace: @beta.name).select_order_map(%i[id restated_count updated_at metadata])

  def proposition(world, text, source)
    HTM.with_namespace(world.name) do
      JOBS::GeneratePropositionsJob.store_proposition(text, source:, robot_id: world.htm.robot_id) { it }
    end
  end

  # Links that no code path makes
  def derive(fact, source)
    HTM.db[:node_links].insert(from_node_id: fact.id, to_node_id: source.id, kind: 'derived_from', process: 'proposition_job')
  end

  def merge_into(node, keep) = HTM.db[:node_links].insert(from_node_id: node.id, to_node_id: keep.id, kind: 'merged_into')

  def assert_no_crossing
    crossing = HTM.db[:node_links].join(Sequel[:nodes].as(:a), id: :from_node_id)
                  .join(Sequel[:nodes].as(:b), id: Sequel[:node_links][:to_node_id])
                  .exclude(Sequel[:a][:namespace] => Sequel[:b][:namespace])

    assert_equal 0, crossing.count
  end

  def reusable_from_another_connection(world, hash)
    Thread.new do
      HTM.with_namespace(world.name) do
        Timeout.timeout(5) { world.htm.long_term_memory.with_reusable_node(hash) { it || :none } }
      end
    end.value
  end

  def unfinished_node = in_acme { HTM::Models::Node.create(content: 'Bob Stone keeps a lighthouse').id }

  # As a queue does it: by name, outside any namespace
  def queued(job, params) = JOBS::Runner.run("HTM::Jobs::#{job}", params.transform_keys(&:to_s))

  def job_classes
    files = Dir[File.expand_path('../lib/htm/jobs/*_job.rb', __dir__)]
    files.map { |file| JOBS.const_get(File.basename(file, '.rb').split('_').map(&:capitalize).join) }
  end

  # The public class methods of a job that take a node's id as a keyword
  def entries_of(job)
    job.singleton_methods(false).select { |name| job.method(name).parameters.intersect?([%i[keyreq node_id], %i[keyreq node_ids]]) }
  end

  def arguments(method, id)
    known = { node_id: id, node_ids: [id], robot_id: @acme.htm.robot_id }
    known.slice(*method.parameters.map(&:last))
  end

  # Model calls that fail as long as the block given says so
  def reply_unless(down)
    answer = ->(reply) { down.call ? raise(OFFLINE, 'offline') : reply }
    HTM.configure do |config|
      config.proposition.enabled = config.entity.enabled = true
      config.embedding_generator   = ->(text) { answer.call(NamespaceTestSupport.vector(text)) }
      config.tag_extractor         = ->(_text, _known) { answer.call(['craft:painting']) }
      config.entity_extractor      = ->(_text, _known) { answer.call([{ 'text' => 'Bob Stone', 'type' => 'person' }]) }
      config.proposition_extractor = ->(_text) { answer.call(['Bob Stone paints old lighthouses every single summer']) }
    end
  end

  # Embedded, tagged, its entity and its proposition stored, all once and in acme
  def assert_worked_on(id)
    db = HTM.db
    refute_nil db[:nodes].where(id:).get(:embedding)
    { tags: 'craft:painting', entities: 'Bob Stone' }.each do |table, name|
      assert_equal [@acme.name], db[table].where(name:, namespace: [@acme.name, @beta.name, 'default']).select_map(:namespace), table
    end
    facts = db[:nodes].where(content: 'Bob Stone paints old lighthouses every single summer', namespace: [@acme.name, @beta.name])
    assert_equal [@acme.name], facts.select_map(:namespace)
    assert_equal 1, db[:node_links].where(from_node_id: facts.select(:id), to_node_id: id).count
  end
end
