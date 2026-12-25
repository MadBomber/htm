# frozen_string_literal: true

require 'namespace_test_support'
require 'htm/node_view'
require 'tmpdir'

# Two namespaces with the same memory: no path may lead from one to the other.
# One test for each way memory is read or written.
class NamespaceIsolationTest < Minitest::Test
  include NamespaceTestSupport

  # Models without a namespace column => the table and key that give them one
  JOIN_MODELS = {
    NodeTag: %i[nodes node_id], RobotNode: %i[nodes node_id], NodeEntity: %i[nodes node_id], NodeLink: %i[nodes from_node_id],
    NodeRelationship: %i[nodes source_id], EntityAlias: %i[entities entity_id], EntityIdentifier: %i[entities entity_id],
    ProfileEntry: %i[entities entity_id]
  }.freeze

  # ---- writing and deduplication ----

  def test_the_same_content_is_one_node_in_each_namespace
    refute_equal @acme.common.id, @beta.common.id
    assert_equal @acme.common.content_hash, @beta.common.content_hash
    assert_equal @acme.common.id, @acme.htm.remember(SHARED)
    assert_equal 1, @beta.common.refresh.restated_count
  end

  def test_the_same_tag_entity_and_robot_are_rows_of_their_own
    assert_empty @acme.entity_ids & @beta.entity_ids
    refute_equal @acme.htm.robot_id, @beta.htm.robot_id
    tag_ids = HTM.db[:tags].where(name: 'database:postgresql', namespace: [@acme.name, @beta.name]).select_map(:id)

    assert_equal 2, tag_ids.size
    assert_equal ['database:postgresql'], @acme.common.tag_names
  end

  def test_a_forgotten_node_of_another_namespace_is_not_restored
    @beta.htm.forget(@beta.own.id)
    @acme.htm.remember(@beta.own.content)

    assert_equal @beta.name, @beta.own.namespace
    assert HTM::Models::Node.across_namespaces.unfiltered.where(id: @beta.own.id).get(:deleted_at) ||
           HTM.db[:nodes].where(id: @beta.own.id).get(:deleted_at)
  end

  def test_the_workflow_writes_to_the_namespace_of_its_instance
    id  = HTM::Workflows::RememberWorkflow.new(@acme.htm).call(content: 'By the workflow', tags: ['database:mysql'])
    row = HTM.db[:nodes].first(id:)

    assert_equal [@acme.name, 'talk-1'], row.values_at(:namespace, :session_id)
    assert_nil HTM.with_namespace(@beta.name) { HTM::Models::Tag.first(name: 'database:mysql') }
  end

  def test_supersedes_and_evidence_refuse_a_foreign_node
    acme = @acme.htm

    assert_raises(HTM::ValidationError) { acme.remember('x', supersedes: @beta.common.id) }
    assert_raises(HTM::ValidationError) { acme.remember('x', evidence: @beta.common.id) }
    assert_raises(HTM::NotFoundError) { acme.confirm(@beta.common.id, evidence: @acme.own.id) }
    assert_raises(HTM::NotFoundError, HTM::ValidationError) { acme.confirm(@acme.common.id, evidence: @beta.own.id) }
    assert_nil HTM.db[:nodes].where(id: @beta.common.id).get(:deleted_at)
  end

  # ---- every search, before fusion ----

  def test_no_search_strategy_finds_a_foreign_node
    HTM.config.relationships.recall_enabled = true
    %i[fulltext vector hybrid].product([false, true]).each do |strategy, with_relevance|
      options = { strategy:, with_relevance:, raw: true, include_history: true }
      rows = @acme.htm.recall(TOPIC, limit: 50, **options)

      refute_empty rows, options.inspect
      assert_only_acme(rows, options.inspect)
    end
  end

  # One source at a time, so a leak cannot hide behind the others
  def test_each_hybrid_source_alone
    HTM.config.relationships.recall_enabled = true
    sources = %i[fulltext tags vector entities]
    sources.each do |source|
      HTM.config.search.disabled_sources = sources - [source]
      rows = @acme.htm.recall('PostgreSQL Alice Chen', strategy: :hybrid, limit: 50, raw: true)

      refute_empty rows, source
      assert_only_acme(rows, source)
    end
  end

  # The candidates themselves: a source that looked elsewhere would spend its places there
  def test_foreign_nodes_take_no_candidate_places
    30.times { @beta.htm.remember("PostgreSQL PostgreSQL PostgreSQL note #{it}") }
    HTM.config.search.disabled_sources = []
    %i[fulltext vector hybrid].each do |strategy|
      assert_equal 1, @acme.htm.recall(TOPIC, strategy:, limit: 1, raw: true).size, strategy
      assert_only_acme(@acme.htm.recall(TOPIC, strategy:, limit: 5, raw: true), strategy)
    end
  end

  def test_search_by_time_and_tags
    ltm = @acme.htm.long_term_memory
    filters = HTM::SearchFilters.build(timeframe: (Time.now - 86_400)..(Time.now + 86_400))

    assert_only_acme(refute_none(ltm.search_with_relevance(filters:)))
    assert_only_acme(refute_none(ltm.search_by_tags(tags: ['database'])))
    assert_only_acme(refute_none(ltm.fetch_candidates_by_timeframe(filters: HTM.with_namespace(@acme.name) { filters }, limit: 50)))
  end

  def test_entity_filters_do_not_reach_foreign_entities
    acme = @acme.htm
    only_in(@beta) { |beta| beta.remember('Zoe Quinn likes PostgreSQL', entities: [{ name: 'Zoe Quinn', type: :person }]) }

    assert_only_acme(refute_none(acme.recall(TOPIC, entity: 'Alice Chen', raw: true)))
    assert_only_acme(refute_none(acme.recall(TOPIC, entity_type: :person, raw: true)))
    assert_empty acme.recall(TOPIC, entity: 'Zoe Quinn')
    assert_empty acme.recall(TOPIC, entity: @beta.person.id)
    assert_empty acme.recall(TOPIC, entity: @beta.person)
  end

  def test_a_stray_link_between_namespaces_is_not_followed
    HTM.config.relationships.recall_enabled = true
    HTM.config.relationships.seed_min_similarity = 0.0
    cross_link!
    HTM.config.search.disabled_sources = %i[fulltext tags entities]

    assert_only_acme(@acme.htm.recall(TOPIC, strategy: :hybrid, raw: true, include_history: true, limit: 50))
    assert_only_acme(@acme.htm.timeline(@acme.own.id))
    in_acme { assert_only_acme(HTM::NodeView.related_entries(@acme.own.id, limit: 50, min_weight: 0)) }
    assert_only_acme(@acme.htm.related_entities('Globex'))
  end

  # ---- caches ----

  def test_the_query_cache_keeps_namespaces_apart
    ltm = HTM::LongTermMemory.new(HTM::Database.default_config)
    found = [@acme, @beta].map do |world|
      HTM.with_namespace(world.name) { ltm.search_fulltext(query: TOPIC, limit: 50).map { it['id'] } }
    end

    assert_equal [@acme, @beta].map { |world| [world.common.id, world.own.id] }, found.map(&:sort)
  end

  def test_the_popular_tags_offered_to_the_extractor_are_the_namespaces_own
    offered = []
    HTM.config.tag_extractor = lambda do |_text, ontology|
      offered << ontology
      ["only-beta:#{@run}"]
    end
    @beta.htm.remember('PostgreSQL in beta only')
    @beta.htm.long_term_memory.query_tag_matches('q')
    offered.clear
    @acme.htm.long_term_memory.query_tag_matches('q')
    @acme.htm.remember('PostgreSQL again in acme')

    refute_empty offered
    refute_includes offered.flatten, "only-beta:#{@run}"
  end

  # ---- timelines and links ----

  def test_timelines
    acme = @acme.htm

    assert_only_acme(refute_none(acme.timeline(TOPIC)))
    assert_only_acme(refute_none(acme.timeline(entity: 'Alice Chen')))
    assert_only_acme(acme.first_mention('Alice Chen'))
    assert_only_acme(acme.first_mention(TOPIC))
    assert_raises(HTM::NotFoundError) { acme.timeline(@beta.common.id) }
    in_acme { assert_empty HTM::Timeline.entries([@beta.common.id]) }
  end

  # ---- entities ----

  def test_entities_are_listed_and_counted_per_namespace
    acme = @acme.htm

    assert_equal(@acme.entity_ids.sort, acme.entities.map { it[:id] }.sort)
    assert_equal 2, acme.entity('Alice Chen')[:mention_count]
    assert_equal([@acme.common.id, @acme.own.id], acme.entity_nodes('Globex').map(&:id).sort)
    assert_equal([[@acme.person.id, 2]], acme.related_entities('Globex').map { it.values_at(:id, :weight) })
    assert_only_acme(acme.entity_report('Globex'))
    assert_empty acme.entities(unmentioned: true)
  end

  def test_an_entity_of_another_namespace_cannot_be_named
    acme = @acme.htm
    foreign = @beta.person

    [foreign, foreign.id, foreign.id.to_s].each { |ref| assert_raises(HTM::NotFoundError) { acme.entity(ref) } }
    assert_raises(HTM::NotFoundError) { acme.merge_entities('Alice Chen', into: foreign.id) }
    assert_raises(HTM::NotFoundError) { acme.delete_entity(foreign.id) }
    assert_raises(HTM::NotFoundError) { acme.forget_entity(foreign.id, confirm: :confirmed) }
    assert_raises(HTM::EntityError) { @acme.person.merge_into!(foreign) }
    assert_nil HTM.db[:entities].where(id: foreign.id).get(:merged_into_id)
  end

  def test_an_alias_and_an_identifier_belong_to_one_namespace
    @beta.htm.alias_entity('Alice Chen', 'Ace')
    HTM::Models::EntityIdentifier.record(entity_id: @beta.person.id, authority: 'orcid', external_id: "orcid:#{@run}")

    in_acme do
      assert_nil HTM::EntityLookup.find('Ace')
      assert_nil HTM::EntityLookup.find("orcid:#{@run}")
      assert_empty HTM::EntityLookup.labels(['Ace'])
      assert_equal @acme.entity_ids.sort, HTM::EntityLookup.named_in('Alice Chen of Globex').map(&:id).sort
    end
    @acme.htm.alias_entity('Globex', 'Ace')
  end

  def test_resolution_creates_an_entity_the_namespace_does_not_have
    only_in(@beta) { |beta| beta.add_entity(@beta.own.id, 'Zoe Quinn', type: :person) }
    HTM.config.entity.resolution = :fuzzy

    in_acme do
      assert_nil HTM::EntityResolver.new(name: 'Zoe Quin', type: :person).find
      assert_empty HTM::Models::Entity.similar_to('Zoe Quinn', type: :person, min_similarity: 0.1).map(&:name) - ['Alice Chen']
      refute_includes HTM::Jobs::GenerateEntitiesJob.existing_entities.values.flatten, 'Zoe Quinn'
    end
  end

  def test_entity_links_refuse_a_foreign_node
    assert_raises(HTM::NotFoundError) { @acme.htm.add_entity(@beta.own.id, 'Alice Chen', type: :person) }
    assert_equal 0, @acme.htm.remove_entity(@beta.own.id, 'Alice Chen')
    in_acme { assert_empty HTM::EntityLookup.by_node(@beta.ids) }
  end

  def test_forgetting_an_entity_forgets_only_here
    @acme.htm.forget_entity('Alice Chen', confirm: :confirmed)

    assert_nil HTM.db[:nodes].where(id: @beta.own.id).get(:deleted_at)
    assert_equal 1, @beta.htm.profile('Alice Chen')[:entries].size
  end

  # ---- profiles ----

  def test_profiles
    acme = @acme.htm
    foreign_entry = @beta.htm.profile('Alice Chen')[:entries].first[:id]

    assert_only_acme(acme.profile('Alice Chen', removed: true))
    assert_only_acme(acme.profile_context('Alice Chen'))
    assert_only_acme(acme.working_memory.assemble_context(strategy: :recent, profile: 'Alice Chen'))
    assert_raises(HTM::NotFoundError) { acme.profile_edit(foreign_entry, content: 'changed') }
    assert_raises(HTM::NotFoundError) { acme.profile_remove(foreign_entry) }
    assert_raises(HTM::NotFoundError) { acme.profile_restore(foreign_entry) }
    assert_raises(HTM::ProfileError) { acme.profile_add('Globex', kind: :identity, content: 'x', sources: [@beta.own.id]) }
    in_acme { assert_empty HTM::Profile::Sources.live(@beta.ids) }
  end

  # ---- tags ----

  def test_tags
    ltm = @acme.htm.long_term_memory
    @beta.htm.remember('PostgreSQL and a tag of beta', tags: ["database:osprey-#{@run}"])

    assert_only_acme(refute_none(ltm.nodes_by_topic('database')))
    assert_only_acme(ltm.nodes_by_topic('database', fuzzy: true))
    assert_only_acme(refute_none(ltm.popular_tags))
    assert_only_acme(refute_none(ltm.search_tags('database', min_similarity: 0.1)))
    assert_only_acme(ltm.topic_relationships(min_shared_nodes: 1))
    assert_empty ltm.node_topics(@beta.own.id)
    assert_empty ltm.get_node_tags(@beta.own.id)
    assert_empty ltm.batch_load_node_tags(@beta.ids)
    assert_raises(HTM::NotFoundError) { ltm.add_tag(node_id: @beta.own.id, tag: 'x') }
    in_acme do
      assert_only_acme([HTM::Models::Tag.tree, HTM::TagUsage.sample_names, HTM::TagVocabulary.tags_under(['database'], limit: 9)])
      assert_equal 1, HTM::Models::Tag.usage[:tags]
    end
  end

  # ---- vocabularies: shared reference data, tags of one namespace ----

  def test_a_vocabulary_is_shared_and_its_tags_are_not
    vocabulary = "iso-#{@run}"
    term = HTM::Models::VocabularyTerm.create(vocabulary:, external_id: 't1', label: 'Old', path: "old-#{@run}")
    worlds = [@acme, @beta].each { |world| world.htm.long_term_memory.add_tag(node_id: world.own.id, tag: "old-#{@run}") }
    in_acme { term.claim_tag }
    links = worlds.map { |world| HTM.db[:tags].where(namespace: world.name, name: "old-#{@run}").get(:vocabulary_term_id) }

    assert_equal [term.id, nil], links

    HTM.with_namespace(@beta.name) { term.claim_tag }
    term.update(path: "new-#{@run}")
    HTM::Vocabulary.send(:rename_tags, vocabulary)

    assert_equal [@acme.name, @beta.name], HTM.db[:tags].where(name: "new-#{@run}").select_order_map(:namespace)
  ensure
    HTM.db[:tags].where(vocabulary_term_id: term&.id).delete
    HTM.db[:vocabulary_terms].where(vocabulary:).delete
  end

  # ---- ids of nodes ----

  def test_calls_by_id_refuse_a_foreign_node
    acme = @acme.htm
    ltm  = acme.long_term_memory
    id   = @beta.own.id

    assert_raises(HTM::NotFoundError) { acme.forget(id) }
    assert_raises(HTM::NotFoundError) { acme.forget(id, soft: false, confirm: :confirmed) }
    assert_raises(HTM::NotFoundError) { acme.restore(@beta.older.id) }
    assert_nil ltm.retrieve(id)
    refute ltm.exists?(id)
    ltm.delete(id)
    ltm.track_access([id])
    ltm.update_last_accessed(id)

    row = HTM.db[:nodes].first(id:)
    assert_equal [nil, 0], row.values_at(:deleted_at, :access_count)
    in_acme do
      assert_raises(HTM::NotFoundError) { HTM::NodeView.find_node!(id) }
      assert_equal 0, HTM::Robots::Actions.merge_metadata(id, 'x' => 1)
    end
  end

  def test_forget_content_and_purge_stay_here
    @beta.htm.forget(@beta.own.id)
    @acme.htm.forget_content(TOPIC)
    @acme.htm.purge_deleted(older_than: Time.now + 60, confirm: :confirmed)

    assert_empty HTM.db[:nodes].where(namespace: @acme.name).all
    assert_equal @beta.ids.sort, HTM.db[:nodes].where(namespace: @beta.name).select_order_map(:id)
    assert_nil HTM.db[:nodes].where(id: @beta.common.id).get(:deleted_at)
  end

  def test_hygiene
    noise = [@acme, @beta].map { |world| world.htm.remember('ok') }

    assert_equal [noise.first], @acme.htm.hygiene_audit[:candidates].map { it[:node_id] } & noise
    skipped = @acme.htm.hygiene_clean([noise.last], confirm: :confirmed)

    assert_equal [{ node_id: noise.last, reason: 'not an active node' }], skipped[:skipped]
  end

  # ---- working memory ----

  def test_working_memory_restores_only_its_own_nodes
    acme  = @acme.htm
    fresh = HTM.new(robot_name: 'shared-name', namespace: @acme.name)
    fresh.working_memory.restore(fresh.robot_id)
    fresh.working_memory.restore(@beta.htm.robot_id)

    assert_equal acme.robot_id, fresh.robot_id
    assert_only_acme(fresh.working_memory.assemble_context(strategy: :recent))
    acme.clear_working_memory

    assert_equal 2, HTM.db[:robot_nodes].where(robot_id: @beta.htm.robot_id, working_memory: true, deleted_at: nil).count
  end

  def test_robot_groups_of_one_name_do_not_share
    groups = [@acme, @beta].map { |world| HTM::RobotGroup.new(name: 'desk', active: ['one'], passive: ['two'], namespace: world.name) }
    acme, beta = groups
    acme.remember('PostgreSQL desk note of the heron')
    beta.remember('PostgreSQL desk note of the osprey')
    sleep 0.3

    refute_equal(*groups.map { it.channel.channel_name })
    assert_equal ['PostgreSQL desk note of the heron'], acme.working_memory_contents.map(&:content)
    assert_only_acme(acme.recall(TOPIC, raw: true))
    assert_only_acme(acme.member('two').working_memory.assemble_context(strategy: :recent))
    acme.clear_working_memory

    assert_equal 1, beta.status[:working_memory_nodes]
    assert_predicate beta, :in_sync?
  ensure
    groups&.each(&:shutdown)
  end

  # ---- files ----

  def test_the_same_file_is_loaded_once_in_each_namespace
    Dir.mktmpdir do |folder|
      path = File.join(folder, 'notes.md')
      File.write(path, "---\ntitle: Notes\n---\n# Notes\n\nPostgreSQL from a file, for both.\n")
      results = [@acme, @beta].map { |world| world.htm.load_file(path) }

      assert_equal([1, 1], results.map { it[:chunks_created] })
      assert_only_acme(refute_none(@acme.htm.nodes_from_file(path)))
      assert_equal 1, @acme.htm.unload_file(path)
      assert_equal 1, @beta.htm.nodes_from_file(path).size
      assert_empty @acme.htm.nodes_from_file(path)
      loader = HTM::Loaders::MarkdownLoader.new(@acme.htm)

      assert_equal @acme.name, HTM.db[:file_sources].first(id: loader.load_file(path)[:file_source_id])[:namespace]
    end
  end

  # ---- jobs, started from outside any namespace ----

  def test_jobs_work_in_the_namespace_of_their_node
    HTM.config.proposition.enabled = true
    HTM.config.entity.enabled = true
    HTM.config.proposition_extractor = ->(_text) { ['Alice Chen plays chess every Friday evening', SHARED] }
    HTM.config.entity_extractor = ->(_text, _known) { [{ 'text' => 'Alice Chen', 'type' => 'person' }] }
    id = @acme.own.id
    before = HTM.db[:nodes].where(namespace: @beta.name).select_order_map(%i[id restated_count updated_at])

    HTM::Jobs::GeneratePropositionsJob.perform(node_id: id, robot_id: @acme.htm.robot_id)
    HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: id)
    HTM::Jobs::GenerateTagsJob.perform(node_id: id)
    HTM::Jobs::GenerateEmbeddingsBatchJob.perform(node_ids: @acme.ids + @beta.ids)
    HTM::Jobs::GenerateRelationshipsJob.perform(node_id: id)

    assert_equal before, HTM.db[:nodes].where(namespace: @beta.name).select_order_map(%i[id restated_count updated_at])
    assert_equal @acme.name, HTM.db[:nodes].where(content: 'Alice Chen plays chess every Friday evening').get(:namespace)
    assert_equal 1, HTM.db[:entities].where(namespace: @acme.name, name: 'Alice Chen').count
    assert_no_crossing
  end

  def test_near_duplicates_are_merged_within_a_namespace
    ids = [@acme, @beta].map { |world| world.htm.remember('PostgreSQL stores many vectors') }
    neighbors = in_acme { HTM::NearDuplicate.neighbors(ids.first, max_distance: 2.0) }
    HTM.config.dedup.enabled = true
    HTM.config.dedup.max_distance = 1.0

    assert_empty refute_none(neighbors).map { it[:id] } - @acme.ids
    assert_nil HTM::NearDuplicate.merge(ids.first)
    refute_nil(in_acme { HTM::NearDuplicate.merge(ids.first) })
    assert_nil HTM.db[:nodes].where(id: ids.last).get(:deleted_at)

    assert_no_crossing
  end

  # ---- robot teams ----

  def test_team_candidates_are_of_one_namespace
    settings = HTM::Robots.settings
    HTM::Robots.team_classes.each_value do |team|
      pending = team.new(htm: @acme.htm, settings:).then { |made| in_acme { made.pending(50) } }

      assert_only_acme(pending, team.name)
      assert_empty entity_ids_in(pending) & @beta.entity_ids, team.name
    end
    [@acme.person, @beta.person].each { HTM.db[:tags].insert(name: "data-base:pg-#{@run}", namespace: it.namespace) }

    assert_empty(in_acme { HTM::Robots.team_class('tag_curator').new.pending(50) }.flat_map(&:values).grep(/osprey/))
  end

  def test_a_team_works_in_the_namespace_of_its_instance
    team = HTM::Robots.team_class('consolidator').new(htm: @acme.htm)

    assert_equal @acme.name, team.namespace
    assert_equal(@acme.name, in_acme { HTM::Robots.team_class('consolidator').new }.htm.namespace)
    assert_operator team.pending_count, :>, 0
  end

  def test_team_actions_refuse_foreign_ids
    actions = HTM::Robots::Actions
    mine    = @acme.own.id
    theirs  = @beta.own.id
    in_acme do
      assert_raises(ArgumentError) { actions.merge_nodes(keep_id: mine, drop_ids: [theirs]) }
      assert_raises(ArgumentError) { actions.supersede_node(stale_id: theirs, current_id: mine, reason: 'x') }
      assert_raises(ArgumentError) { actions.record_conflict(node_ids: [mine, theirs], reason: 'x') }
      assert_raises(ArgumentError) { actions.archive_nodes(htm: @acme.htm, node_ids: [mine, theirs], summary: 'x') }
      assert_raises(ArgumentError) { actions.merge_entities(from_id: @acme.person.id, into_id: @beta.person.id) }
      assert_raises(ArgumentError) { actions.alias_entity(entity_id: @beta.person.id, alias_text: 'A') }
      assert_raises(ArgumentError) { actions.add_profile_entry(entity_id: @beta.person.id, node_id: mine, kind: 'identity', content: 'x') }
      assert_raises(ArgumentError) { actions.merge_tags(from: "database:osprey-#{@run}", into: 'x') }
    end
  end

  def test_merging_tags_leaves_the_other_namespace_alone
    in_acme { HTM::Robots::Actions.merge_tags(from: 'database:postgresql', into: 'database:pg') }

    assert_equal ['database:postgresql'], @beta.own.tag_names
  end

  # A row copied without its namespace would land in 'default'
  def test_the_old_wording_kept_by_a_rewrite_stays_in_the_namespace
    in_acme { HTM::Robots::Actions.merge_nodes(keep_id: @acme.common.id, drop_ids: [@acme.own.id], content: 'Rewritten') }
    versions = HTM.db[:nodes].where(content: SHARED).exclude(namespace: @beta.name).select_map(%i[namespace session_id])

    assert_equal [[@acme.name, 'talk-1']], versions
  end

  # ---- recall log, statistics, views ----

  def test_the_recall_log
    HTM.config.recall_log.enabled = true
    [@acme, @beta].each { |world| world.htm.recall("PostgreSQL #{world.secret}") }
    in_acme do
      assert_only_acme(refute_none(HTM::RecallLog.recent))
      assert_empty HTM::RecallLog.for_node(@beta.own.id)
    end
  end

  def test_pruning_the_recall_log_counts_every_namespace
    HTM.config.recall_log.enabled = true
    3.times { @beta.htm.recall(TOPIC) }
    @acme.htm.recall(TOPIC)
    in_acme { HTM::RecallLog.prune!(max_rows: 1) }

    assert_equal [@acme.name], HTM.db[:recall_logs].select_map(:namespace)
  end

  def test_statistics_count_one_namespace
    stats = @acme.htm.long_term_memory.stats
    in_acme do
      view = HTM::NodeView.memory_statistics

      assert_equal [2, 1], view[:nodes].values_at(:active, :deleted)
      assert_equal [1, 1, 0], [view[:tags][:total], view[:robots][:total], view[:files][:total]]
      assert_only_acme([HTM::NodeView.robot_entries(limit: 9), HTM::NodeView.deleted_entries(limit: 9)])
    end
    assert_equal [2, 1, 1], stats.values_at(:total_nodes, :total_tags, :active_robots)
    assert_equal({ @acme.htm.robot_id => 2 }, stats[:nodes_by_robot])
  end

  def test_namespaces_in_use
    assert_equal([2, 2], HTM.namespaces.values_at(@acme.name, @beta.name))
  end

  # ---- the models of join tables ----

  # Tools clear whole tables with them: htm-cli's `tags rebuild` deletes NodeTag.dataset
  def test_clearing_a_join_model_clears_one_namespace
    @beta.htm.alias_entity('Globex', 'GX')
    HTM.with_namespace(@beta.name) { HTM::Models::EntityIdentifier.record(entity_id: @beta.person.id, authority: 'orcid', external_id: @run) }
    before = join_rows(@beta)

    refute_includes before.values, 0
    in_acme do
      JOIN_MODELS.each_key { |name| HTM::Models.const_get(name).dataset.delete }
      HTM::Models::NodeTag.with_deleted.delete
      HTM::Models::RobotNode.deleted.delete
    end

    assert_equal before, join_rows(@beta)
    assert_equal [0], join_rows(@acme).values_at(:NodeTag, :NodeEntity, :NodeLink, :NodeRelationship).uniq
  end

  # ---- objects used after the call ----

  def test_a_node_in_hand_keeps_to_its_namespace
    found = @acme.htm.entity_nodes('Globex').max_by(&:id)

    assert_equal 'default', HTM::Namespace.home
    assert_equal ['database:postgresql'], found.tag_names
    assert_equal ['database:postgresql'], found.tags.map(&:name)
    assert_equal @acme.entity_ids.sort, found.entities.map(&:id).sort
    found.add_tags(['database:other'])
    found.update(metadata: { 'seen' => true })

    assert_equal({ 'seen' => true }, found.refresh.metadata.to_h.slice('seen'))
    assert_equal 2, found.entities.first.mention_count
    assert_equal 2, found.tags_dataset.count
    assert_equal [@acme.name], HTM.db[:tags].where(name: 'database:other').select_map(:namespace) & [@acme.name, @beta.name]
  end

  def test_a_dataset_keeps_the_namespaces_it_was_made_for
    dataset = in_acme { HTM::Models::Node.dataset.in_namespace(@acme.name) }

    assert_equal 2, dataset.count
    assert_operator HTM::Models::Node.dataset.across_namespaces.count, :>=, 4
  end

  # ---- reading several, on request ----

  def test_recall_reads_other_namespaces_only_when_told_to
    acme = @acme.htm
    both = acme.recall(TOPIC, namespace: [@acme.name, @beta.name], raw: true, limit: 50)
    all  = acme.recall(TOPIC, namespace: :all, raw: true, limit: 1000, strategy: :hybrid)

    assert_equal([@acme, @beta].flat_map { [it.common.id, it.own.id] }.sort, both.map { it['id'] }.sort)
    assert_equal([@acme.name, @beta.name], both.map { it['namespace'] }.uniq.sort)
    assert_empty([@acme.common.id, @beta.common.id] - all.map { it['id'] })
    assert_equal([@beta.name], acme.recall(TOPIC, namespace: @beta.name, raw: true).map { it['namespace'] }.uniq)
    assert_only_acme(acme.recall(TOPIC, raw: true, limit: 50))
    refute_includes acme.recall(TOPIC, raw: true).first.keys, 'namespace'
    entries = in_acme { HTM::NodeView.recall_entries(both) }

    assert_equal both.size, entries.size
  end

  def test_a_wide_recall_writes_nothing_elsewhere
    links = -> { HTM.db[:robot_nodes].where(node_id: @beta.ids).select_order_map(%i[id working_memory updated_at]) }
    before = links.call
    @acme.htm.recall(TOPIC, namespace: :all, raw: true, limit: 100)

    assert_equal before, links.call
    assert_empty HTM.db[:robot_nodes].where(node_id: @beta.ids, robot_id: @acme.htm.robot_id).all
  end

  # ---- the statements themselves ----

  # Every statement on a table with a namespace names it, or takes rows whose
  # ids came from a statement that did. Pruning the recall log is the exception:
  # its limits are for the table.
  def test_every_statement_is_limited
    statements = logged { exercise(@acme.htm) }
    tables     = /\b(?:FROM|JOIN|UPDATE|INTO) "?(?:nodes|tags|entities|file_sources|robots|recall_logs)\b/
    unlimited  = statements.grep(tables).grep_v(/namespace"? (?:=|IN) ?\(?'acme/).grep_v(/\AINSERT.*'acme-/m)
                           .grep_v(/WHERE \("id" (?:=|IN) \(?\d+/).grep_v(/\ADELETE FROM "recall_logs"/)

    assert_operator statements.grep(tables).size, :>, 100
    assert_empty unlimited
  end

  private

  # Rows of every join table that belong to a world, read past the models
  def join_rows(world)
    JOIN_MODELS.to_h do |name, (table, key)|
      [name, HTM.db[HTM::Models.const_get(name).table_name].where(key => HTM.db[table].where(namespace: world.name).select(:id)).count]
    end
  end

  def refute_none(answer) = answer.tap { refute_empty it }

  def only_in(world) = yield(world.htm)

  def entity_ids_in(pending) = pending.flat_map { it.values_at(:a, :b, :entity_id) }.grep(Integer)

  # Rows no code path makes: from acme's nodes to beta's
  def cross_link!
    now = Time.now
    @beta.ids.each do |theirs|
      HTM.db[:node_relationships].insert(source_id: @acme.own.id, target_id: theirs, rel_type: 'related_to', weight: 1.0,
                                         origin: 'explicit', created_at: now, updated_at: now)
      HTM.db[:node_links].insert(from_node_id: @acme.own.id, to_node_id: theirs, kind: 'supersedes', reason: @beta.secret)
      HTM.db[:node_entities].insert(node_id: theirs, entity_id: @acme.company.id, surface_text: 'Globex')
    end
  end

  def assert_no_crossing
    db = HTM.db
    { node_links: %i[from_node_id to_node_id], node_relationships: %i[source_id target_id] }.each do |table, (from, to)|
      crossing = db[table].join(Sequel[:nodes].as(:a), id: from).join(Sequel[:nodes].as(:b), id: Sequel[table][to])
                          .exclude(Sequel[:a][:namespace] => Sequel[:b][:namespace])
      assert_equal 0, crossing.count, table
    end
    { tags: :tag_id, entities: :entity_id }.each do |table, key|
      links = { tags: :node_tags, entities: :node_entities }.fetch(table)
      crossing = db[links].join(:nodes, id: :node_id).join(table, id: Sequel[links][key])
                          .exclude(Sequel[:nodes][:namespace] => Sequel[table][:namespace])
      assert_equal 0, crossing.count, links
    end
  end

  def exercise(htm)
    HTM.config.recall_log.enabled = true
    %i[fulltext vector hybrid].each { htm.recall('PostgreSQL Alice Chen', strategy: it, include_history: true, raw: true, entity: 'Globex') }
    htm.recall(TOPIC, with_relevance: true)
    id = htm.remember('PostgreSQL once more', entities: [{ name: 'Bob', type: :person }])
    htm.entities
    htm.entity_report('Globex')
    htm.timeline(TOPIC)
    htm.first_mention(TOPIC)
    htm.profile_context('Alice Chen')
    htm.hygiene_audit
    htm.session_nodes('talk-1')
    htm.long_term_memory.stats
    htm.long_term_memory.nodes_by_topic('database')
    htm.long_term_memory.popular_tags
    htm.long_term_memory.search_tags('database')
    htm.forget(id)
    htm.restore(id)
    HTM::Robots.team_classes.each_value { |team| team.new(htm:).pending_count }
  end

  def logged
    lines  = []
    logger = Logger.new(StringIO.new)
    logger.formatter = ->(_severity, _time, _program, message) { (lines << message.sub(/\A\([\d.]+s\) /, '')).then { '' } }
    HTM.db.loggers << logger
    yield
    lines
  ensure
    HTM.db.loggers.delete(logger)
  end
end
