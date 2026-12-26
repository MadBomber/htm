# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/caretakers'
require_relative '../lib/atlas/health'
require_relative '../lib/atlas/health_life'
require_relative '../lib/atlas/health_notes'
require_relative '../lib/atlas/routes/memory'

# What a robot decides, without a model: it calls the tools it is told to call
class ScriptedRobot
  attr_reader :answers

  def initialize(team, calls)
    @team    = team
    @calls   = calls
    @answers = []
  end

  def run(_brief, **)
    tools = Atlas::Caretakers.tools(@team).to_h { [it.name.split('--').last, it] }
    @calls.each { |name, arguments| @answers << tools.fetch(name).call(**arguments) }
  end
end

# The list of cases, with the cases a test puts there
class HandmadeQueue < Atlas::Caretakers::Queue
  def initialize(slug, *cases)
    super(HTM::Robots.team_classes.transform_values { it.new(settings: Atlas::Caretakers.settings) })
    @found[slug] = Found.none('ready').with(cases: cases.to_h { [self.class.key(slug, it), it] })
  end

  def key(slug) = @found[slug].cases.keys.first
end

# The caretakers on a real database. Everything, the proposals that are
# applied included, happens in a transaction that is rolled back, in a
# namespace of its own.
class AtlasCaretakersTest < Minitest::Test
  NAMESPACE = 'atlas-test'

  def around
    HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.db
    HTM.db.transaction(rollback: :always) { HTM.with_namespace(NAMESPACE) { yield } }
  rescue Sequel::DatabaseConnectionError => e
    skip "no database: #{e.message}"
  end

  def with_world = around { make_world; yield }

  def make_world
    @robot  = insert(:robots, name: "test #{object_id}")
    @memory = ['Exercise improves balance.', 'Balance is improved by exercise.', 'Exercise does not improve balance.'].map do |text|
      insert(:nodes, content: text, content_hash: Digest::SHA256.hexdigest(text), token_count: 5, epistemic_status: 'extracted', occurred_at: Time.new(2020, 1, 1))
    end
    HTM.db[:nodes].where(id: @memory.last).update(occurred_at: Time.new(2024, 1, 1))
    @tags = %w[health:exercises:balance health:exercise:balance].map { insert(:tags, name: it) }
    HTM.db[:node_tags].insert(node_id: @memory.first, tag_id: @tags.first)
    @entities = ['trisomy 21', 'trisomy-21 syndrome'].map { insert(:entities, name: it, entity_type: 'disease') }
  end

  def insert(table, **row) = HTM.db[table].insert(namespace: NAMESPACE, **row)

  def proposals(slug, kase, *calls)
    @queue = HandmadeQueue.new(slug, kase)
    dataset = AtlasTestRows.dataset
    @robots = []
    Atlas::Caretakers::Proposals.new(queue: @queue, settings: Atlas::Caretakers.settings, dataset: -> { dataset },
                                     robots: ->(team, **, &_tell) { ScriptedRobot.new(team, calls).tap { @robots << it } })
  end

  def ask(all, slug) = all.ask(slug, @queue.key(slug)) { |_name, _payload| nil }

  # Rows and checksum of every table
  def fingerprint(tables = HTM.db.tables.sort)
    tables.to_h { |table| [table, HTM.db.fetch("SELECT count(*) AS rows, md5(coalesce(string_agg(t::text, '|' ORDER BY t::text), '')) AS sum FROM #{table} t").first] }
  end

  # The same for what is quick to read: after each decision, to name the one at fault
  def quick_fingerprint = fingerprint(%i[tags entities entity_aliases robots node_links profile_entries]).merge(
    nodes: HTM.db[:nodes].select_order_map(%i[id updated_at deleted_at content_hash]).hash, node_tags: HTM.db[:node_tags].select_order_map(%i[id deleted_at]).hash
  )

  def pair    = { node_id: @memory[0], other_id: @memory[1], distance: 0.02 }
  def group   = { node_id: @memory[2], others: @memory.first(2) }
  def tags    = { a: 'health:exercises:balance', b: 'health:exercise:balance', similarity: 0.9 }
  def spelled = { a: @entities[0], b: @entities[1], type: 'disease', a_name: 'trisomy 21', b_name: 'trisomy-21 syndrome', similarity: 0.7, contained: true, same_identifier: false }

  # Each decision a robot can take: team, case, tool, arguments
  def decisions
    [['tag_curator', tags, 'merge_tags', { from: tags[:a], into: tags[:b] }],
     ['consolidator', pair, 'merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s }],
     ['consolidator', pair, 'merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s, content: 'Exercise improves balance for sure.' }],
     ['contradiction_detector', group, 'supersede_node', { stale_id: @memory[0], current_id: @memory[2], reason: 'newer' }],
     ['contradiction_detector', group, 'record_conflict', { node_ids: @memory.values_at(0, 2).join(','), reason: 'they differ' }],
     ['archivist', { tag: 'health', node_ids: @memory }, 'archive_nodes', { node_ids: @memory.join(','), summary: 'Trials disagree about balance.', confidence: 0.8 }],
     ['entity_curator', spelled, 'merge_entities', { from_id: @entities[1], into_id: @entities[0] }],
     ['entity_curator', spelled, 'alias_entity', { entity_id: @entities[0], alias_text: 'T21' }],
     ['entity_curator', spelled, 'keep_entities_separate', { entity_ids: @entities.join(','), reason: 'not the same' }],
     ['consolidator', pair, 'pass', { reason: 'fine' }]]
  end

  def test_asking_changes_nothing_whatever_the_robot_decides
    with_world do
      everything = fingerprint
      before     = quick_fingerprint
      decisions.each do |slug, kase, tool, arguments|
        proposal = ask(proposals(slug, kase, [tool, arguments]), slug)

        assert_equal tool, proposal[:action].to_s
        assert_equal arguments, proposal[:arguments]
        refute_empty proposal[:changes]
        refute_empty proposal[:undo]
        assert_equal before, quick_fingerprint, "#{tool} left something behind"
      end

      assert_equal everything, fingerprint
    end
  end

  def test_applying_merges_the_tags_that_were_proposed
    with_world do
      all = proposals('tag_curator', tags, ['merge_tags', { from: tags[:a], into: tags[:b] }])
      proposal = ask(all, 'tag_curator')

      assert_includes proposal[:changes], "1 memory gets the tag #{tags[:b]}."
      all.apply(proposal[:id])

      assert_equal [tags[:b]], HTM::Models::Node.first(id: @memory.first).tag_names
      refute_nil HTM.db[:tags].where(id: @tags.first).get(:deleted_at)
      assert_equal 0, @queue.status['tag_curator'][:waiting]
      assert_equal ['applied'], all.list('applied').map { it[:state] }
      assert_raises(Atlas::Caretakers::Proposals::Gone) { all.apply(proposal[:id]) }
    end
  end

  def test_an_entity_merge_can_be_undone
    with_world do
      all = proposals('entity_curator', spelled, ['merge_entities', { from_id: @entities[1], into_id: @entities[0] }])
      proposal = ask(all, 'entity_curator')
      merged   = -> { HTM.db[:entities].where(id: @entities[1]).get(:merged_into_id) }

      assert proposal[:back]
      all.apply(proposal[:id])

      assert_equal @entities[0], merged.call
      all.undo(proposal[:id])

      assert_nil merged.call
    end
  end

  def test_a_retired_memory_is_marked_and_the_case_reviewed
    with_world do
      all = proposals('contradiction_detector', group, ['supersede_node', { stale_id: @memory[0], current_id: @memory[2], reason: 'newer' }])
      proposal = ask(all, 'contradiction_detector')

      assert_equal({ @memory[2] => 'keep', @memory[0] => 'go' }, proposal[:marks])
      all.apply(proposal[:id])

      refute_nil HTM.db[:nodes].where(id: @memory[0]).get(:deleted_at)
      assert HTM.db[:nodes].where(id: @memory[2]).get(Sequel.lit("jsonb_exists(metadata->'robot_review', 'contradiction_detector')"))
    end
  end

  def test_the_robot_hears_why_htm_refuses_and_decides_again
    with_world do
      all = proposals('tag_curator', tags, ['merge_tags', { from: tags[:a], into: tags[:a] }], ['pass', { reason: 'fine' }])
      proposal = ask(all, 'tag_curator')

      assert_equal({ error: 'cannot merge a tag into itself' }, @robots.first.answers.first)
      assert_equal 'keep', proposal[:verdict]
    end
  end

  def test_the_robot_acts_only_on_the_entities_of_its_case
    with_world do
      all = proposals('entity_curator', spelled, ['merge_entities', { from_id: @entities[1], into_id: @entities.max + 1000 }])

      assert_nil ask(all, 'entity_curator')
      assert_match(/not part of this case/, @robots.first.answers.first[:error])
    end
  end

  def test_a_proposal_is_refused_when_its_memory_changed_since
    with_world do
      all = proposals('consolidator', pair, ['merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s }])
      proposal = ask(all, 'consolidator')
      HTM.db[:nodes].where(id: @memory[1]).update(content: 'Something else.')

      assert_raises(Atlas::Caretakers::Proposals::Gone) { all.apply(proposal[:id]) }
      assert_nil HTM.db[:nodes].where(id: @memory[1]).get(:deleted_at)
    end
  end

  def test_a_dismissed_proposal_leaves_the_case_on_the_list
    with_world do
      all = proposals('consolidator', pair, ['pass', { reason: 'fine' }])
      all.dismiss(ask(all, 'consolidator')[:id])

      assert_equal 1, @queue.status['consolidator'][:waiting]
      assert_empty all.open_ids
    end
  end

  # Each tool that names memories or tags, naming one the case is not about
  def beyond
    outside = insert(:nodes, content: 'Another matter.', content_hash: 'o' * 64, epistemic_status: 'extracted')
    insert(:tags, name: 'health:sleep')
    [['tag_curator', tags, :merge_tags, { from: 'health:sleep', into: tags[:b] }],
     ['tag_curator', tags, :merge_tags, { from: tags[:a], into: 'health:sleep' }],
     ['tag_curator', tags, :merge_tags, { from: tags[:a], into: 'health:new:balance' }],
     ['consolidator', pair, :merge_nodes, { keep_id: @memory[0], drop_ids: "#{@memory[1]},#{outside}" }],
     ['consolidator', pair, :merge_nodes, { keep_id: outside, drop_ids: @memory[1].to_s }],
     ['contradiction_detector', { node_id: @memory[0], others: [@memory[1]] }, :supersede_node, { stale_id: outside, current_id: @memory[0], reason: 'newer' }],
     ['contradiction_detector', { node_id: @memory[0], others: [@memory[1]] }, :supersede_node, { stale_id: @memory[0], current_id: outside, reason: 'newer' }],
     ['contradiction_detector', group, :record_conflict, { node_ids: "#{@memory[0]},#{outside}", reason: 'they differ' }],
     ['archivist', { tag: 'health', node_ids: @memory }, :archive_nodes, { node_ids: [*@memory, outside].join(','), summary: 'All about balance.', confidence: 0.8 }],
     ['entity_curator', spelled, :alias_entity, { entity_id: insert(:entities, name: 'sleep', entity_type: 'disease'), alias_text: 'rest' }]]
  end

  def test_a_proposal_goes_not_beyond_its_case
    with_world do
      beyond.each do |slug, kase, tool, arguments|
        all = proposals(slug, kase, [tool.to_s, arguments], ['pass', { reason: 'fine' }])

        assert_equal :pass, ask(all, slug)[:action], "#{tool} #{arguments}"
        assert_match(/not part of this case/, @robots.first.answers.first[:error])
      end
    end
  end

  def test_applying_checks_the_case_again
    with_world do
      beyond.each do |slug, kase, action, arguments|
        before   = quick_fingerprint
        decision = Atlas::Caretakers::Rehearsal::Decision.new(action:, tool: action.to_s, arguments:, result: {})
        team     = HTM::Robots.team_class(slug).new(settings: Atlas::Caretakers.settings).extend(Atlas::Caretakers::Rehearsal::Doing)

        assert_match(/not part of this case/, assert_raises(ArgumentError) { team.carry_out(kase, decision) }.message)
        assert_equal before, quick_fingerprint
      end
    end
  end

  def test_an_article_that_changed_in_the_database_is_noticed_though_the_page_has_the_old_one
    with_world do
      rows    = AtlasTestRows.rows(memories: [AtlasTestRows.article(@memory[0], 'Exercise', occurred_at: Time.now), AtlasTestRows.article(@memory[1], 'Balance', occurred_at: Time.now)],
                                   entities: [], aliases: [], tags: [], links: [], mentions: [], taggings: [], relationships: [], robot_nodes: [])
      dataset = Atlas::Dataset.new(rows)
      queue   = HandmadeQueue.new('consolidator', pair)
      all     = Atlas::Caretakers::Proposals.new(queue:, settings: Atlas::Caretakers.settings, dataset: -> { dataset },
                                                 robots: ->(team, **, &_) { ScriptedRobot.new(team, [['merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s }]]) })
      proposal = all.ask('consolidator', queue.key('consolidator')) { |_name, _payload| nil }

      assert_equal(%w[article article], proposal[:sides].map { it[:kind] })
      HTM.db[:nodes].where(id: @memory[0]).update(content: 'Balance is not improved.', content_hash: 'n' * 64)

      assert_raises(Atlas::Caretakers::Proposals::Gone) { all.apply(proposal[:id]) }
      assert_nil HTM.db[:nodes].where(id: @memory[1]).get(:deleted_at)
    end
  end

  def test_a_memory_that_has_propositions_is_not_retired
    with_world do
      child = insert(:nodes, content: 'Drawn from it.', content_hash: 'c' * 64, epistemic_status: 'extracted')
      HTM.db[:node_links].insert(from_node_id: child, to_node_id: @memory[1], kind: 'derived_from', process: 'proposition_job')

      assert_equal Set[@memory[1]], Atlas::Caretakers::Bounds.sources(@memory)
      all = proposals('consolidator', pair, ['merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s }], ['merge_nodes', { keep_id: @memory[1], drop_ids: @memory[0].to_s }])

      assert_equal @memory[1], ask(all, 'consolidator')[:arguments][:keep_id]
      assert_match(/source of other memories/, @robots.first.answers.first[:error])
    end
  end

  def test_undoing_a_retired_memory_puts_back_until_when_it_was_true
    [nil, Time.new(2023, 5, 6)].each do |valid_until|
      with_world do
        HTM.db[:nodes].where(id: @memory[0]).update(valid_until:)
        all = proposals('contradiction_detector', group, ['supersede_node', { stale_id: @memory[0], current_id: @memory[2], reason: 'newer' }])
        id  = ask(all, 'contradiction_detector')[:id]
        all.apply(id)

        refute_nil HTM.db[:nodes].where(id: @memory[0]).get(:valid_until)
        all.undo(id)

        assert_equal [nil, valid_until], HTM.db[:nodes].where(id: @memory[0]).get(%i[deleted_at valid_until])
      end
    end
  end

  def test_undoing_a_merge_brings_the_retired_memory_back
    with_world do
      all = proposals('consolidator', pair, ['merge_nodes', { keep_id: @memory[1], drop_ids: @memory[0].to_s }])
      proposal = ask(all, 'consolidator')
      all.apply(proposal[:id])
      gone = -> { HTM.db[:nodes].where(id: @memory[0]).get(:deleted_at) }

      refute_nil gone.call
      assert proposal[:back]
      all.undo(proposal[:id])

      assert_nil gone.call
      assert_equal 1, HTM.db[:node_tags].where(node_id: @memory[0], deleted_at: nil).count
      assert_raises(Atlas::Caretakers::Proposals::Gone) { all.undo(proposal[:id]) }
    end
  end

  def test_agreeing_that_two_tags_stay_lasts_for_the_next_look
    with_world do
      all = proposals('tag_curator', tags, ['pass', { reason: 'not the same' }])
      proposal = ask(all, 'tag_curator')
      curator  = @queue.instance_variable_get(:@teams)['tag_curator']

      refute_empty curator.pending(10)
      all.apply(proposal[:id])

      assert_empty curator.pending(10)
      assert_match(/after the app was restarted/, proposal[:undo])
    end
  end

  def test_the_kept_text_repeated_is_no_new_wording
    with_world do
      [' Exercise improves balance. ', ' '].each do |content|
        proposal = ask(proposals('consolidator', pair, ['merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s, content: }]), 'consolidator')
        plain    = ask(proposals('consolidator', pair, ['merge_nodes', { keep_id: @memory[0], drop_ids: @memory[1].to_s }]), 'consolidator')

        assert_equal plain.values_at(:title, :changes, :arguments), proposal.values_at(:title, :changes, :arguments)
      end
    end
  end

  # A finding about the articles counts nothing that is in another namespace
  def test_health_counts_the_articles_namespace_only
    with_world do
      before = health_counts
      HTM.db[:tags].insert(namespace: Atlas::NAMESPACE, name: 'atlas:test:one')
      HTM.db[:entities].insert(namespace: Atlas::NAMESPACE, name: 'elsewhere', entity_type: 'disease')
      HTM.db[:recall_logs].insert(namespace: Atlas::NAMESPACE, query: 'elsewhere', strategy: 'vector')

      assert_equal before, health_counts
      HTM.db[:tags].insert(namespace: HTM.config.namespace, name: 'atlas:test:one')

      assert_equal before.first + 1, health_counts.first
    end
  end

  def health_counts = [Atlas::Health::Numbers.new.vocabulary[:own], Atlas::Health::Life.timeline.to_json]

  # As Apply and Undo answer: the helper forgets what the searches keep
  def test_after_a_change_every_instance_searches_again
    with_world do
      stand_in(Atlas::Memory, :@instances, {}) do
        look = -> { %w[one two].map { |name| Atlas::Memory.with("Test #{name}", namespace: NAMESPACE) { |htm| htm.recall('balance', strategy: :fulltext, raw: true).map { it['id'] } } } }

        assert(look.call.all? { it.include?(@memory[0]) })
        HTM.db[:nodes].where(id: @memory[0]).update(deleted_at: Time.now)

        assert(look.call.all? { it.include?(@memory[0]) }, 'nothing was cached, so this test shows nothing')
        Class.new { include Atlas::Routes::Memory::Helpers }.new.reread(nil)

        assert(look.call.none? { it.include?(@memory[0]) })
      end
    end
  end

  def stand_in(object, variable, value)
    old = object.instance_variable_get(variable)
    object.instance_variable_set(variable, value)
    yield
  ensure
    object.instance_variable_set(variable, old)
  end

  def test_notes_are_forgotten_and_restored_in_their_own_namespace_only
    with_world do
      note = HTM.db[:nodes].insert(namespace: Atlas::NAMESPACE, content: 'A note', content_hash: 'x' * 64, epistemic_status: 'inferred')
      gone = -> { !HTM.db[:nodes].where(id: note).get(:deleted_at).nil? }
      Atlas::Health::Notes.forget(note)

      assert gone.call
      Atlas::Health::Notes.restore(note)

      refute gone.call
      assert_raises(HTM::NotFoundError) { Atlas::Health::Notes.forget(@memory.first) }
    end
  end
end

class AtlasCaretakersQueueTest < Minitest::Test
  Queue = Atlas::Caretakers::Queue

  # Finds what it is given; cases with need: false need no robot
  Finder = Struct.new(:slug, :rows) do
    def pending(limit) = rows.first(limit)
    def needs_robot?(row) = row.fetch(:need, true)
  end

  def queue(slug, rows) = Queue.new({ slug => Finder.new(slug, rows) }).look.finish

  def test_it_tells_cases_from_what_is_ticked_off
    status = queue('contradiction_detector', [{ node_id: 1 }, { node_id: 2, need: false }]).status['contradiction_detector']

    assert_equal ['ready', 1, 1], status.values_at(:state, :waiting, :ticked)
  end

  def test_two_memories_nearest_to_each_other_are_one_case_and_the_closest_come_first
    found = queue('consolidator', [{ node_id: 5, other_id: 6, distance: 0.05 }, { node_id: 1, other_id: 2, distance: 0.01 }, { node_id: 2, other_id: 1, distance: 0.01 }])

    assert_equal [1, 5], found.page('consolidator', 0, 9).map { |_key, kase| kase[:node_id] }
    assert_equal [0.05, 0.01, 0.01], found.distances
  end

  def test_articles_with_propositions_are_no_case_for_retiring
    sources = Set[1, 2]
    pairs   = [{ node_id: 1, other_id: 2 }, { node_id: 1, other_id: 5 }, { node_id: 5, other_id: 6 }]
    groups  = [{ tag: 'a', node_ids: [1, 2] }, { tag: 'b', node_ids: [1, 5] }]

    assert_equal pairs.last(2), Queue.without_sources('consolidator', pairs, sources)
    assert_equal [{ tag: 'b', node_ids: [5] }], Queue.without_sources('archivist', groups, sources)
    assert_equal pairs, Queue.without_sources('contradiction_detector', pairs, sources)
  end

  def test_a_team_that_fails_says_so
    broken = Finder.new('archivist', nil)
    level = HTM.logger.level
    HTM.logger.level = Logger::FATAL
    status = Queue.new({ 'archivist' => broken }).look.finish.status['archivist']

    assert_equal 'failed', status[:state]
    refute_nil status[:error]
  ensure
    HTM.logger.level = level
  end

  def test_retiring_takes_away_the_cases_of_a_thing_in_the_named_teams
    found = queue('entity_curator', [{ a: 1, b: 2 }, { a: 2, b: 3 }, { a: 4, b: 5 }])
    found.retire(['entity_curator'], [2])

    assert_equal([{ a: 4, b: 5 }], found.page('entity_curator', 0, 9).map(&:last))
  end
end

class AtlasHealthTest < Minitest::Test
  Health = Atlas::Health

  def numbers(**changes)
    { hygiene: { scanned: 10, noise: 0, secrets: 0 }, identifiers: { entities: 8, known: 0, could: 3, records: 100 }, authorities: { 'hgnc' => 100 },
      vocabulary: { own: 5, same: 2, mesh: 7, terms: 1000 }, coverage: [{ id: 'entities', propositions: { have: 6, of: 9 }, articles: { have: 1, of: 1 } }],
      embeddings: { with: 10, stale: 0, profiles: [{ model: 'nomic', prefix: 'search_document: ', count: 10 }] }, epistemics: { 'asserted' => 1, 'extracted' => 9 }, rooted: 9,
      times: { 'derived' => 8, 'inferred' => 1 }, merged: 0, storage: [], namespaces: [] }.merge(changes)
  end

  def finding(id, **) = Health.build(numbers(**))[:findings].find { it[:id] == id }

  def test_what_needs_doing_comes_first
    levels = Health.build(numbers)[:findings].map { it[:level] }

    assert_equal(levels.sort_by { Health::LEVELS.index(it) }, levels)
    assert_equal 'act', levels.first
  end

  def test_the_audit_is_good_news_only_when_it_found_nothing
    assert_equal 'good', finding('noise')[:level]
    assert_equal '3 memories should not be here', finding('noise', hygiene: { scanned: 10, noise: 2, secrets: 1 })[:title]
  end

  def test_two_embedding_models_are_a_problem
    mixed = { with: 10, stale: 4, profiles: [{ model: 'a', prefix: '', count: 6 }, { model: 'b', prefix: '', count: 4 }] }

    assert_equal 'act', finding('embeddings', embeddings: mixed)[:level]
  end

  def test_a_finding_about_nothing_is_not_made
    assert_nil finding('spelled')
    assert_nil finding('times', times: { 'derived' => 9 })
    assert_nil finding('identifiers', identifiers: { entities: 8, known: 0, could: 0, records: 0 })
  end

  def test_the_timeline_leaves_out_the_pauses
    assert_equal [{ from: 0, until: 900 }, { from: 90_000, until: 90_300 }], Health::Life.stretches([600, 0, 300, 90_000])
    assert_empty Health::Life.stretches([])
  end

  def test_a_note_names_what_it_rests_on_and_not_its_question_twice
    row  = { id: 9, content: "Why?\n\nBecause.", metadata: { 'question' => 'Why?', 'memory_ids' => [11], 'article_ids' => [1, 999] }, epistemic_status: 'inferred',
             confidence: 0.7, created_at: Time.now, deleted_at: nil }
    note = Health::Notes.note(row, [], AtlasTestRows.dataset)

    assert_equal ['Because.', 'inferred', false], note.values_at(:text, :status, :forgotten)
    assert_equal([['proposition', 11], ['article', 1]], note[:evidence].map { it.values_at(:kind, :id) })
  end
end

class AtlasShareTest < Minitest::Test
  HEALTH = File.expand_path('../public/js/memory/health.js', __dir__)

  def test_all_means_all
    skip 'no node' unless system('which node', out: File::NULL)
    script = "import { share } from #{JSON.generate("file://#{HEALTH}")}; console.log(JSON.stringify([[3923, 3924], [3924, 3924], [1, 3924], [0, 9], [0, 0]].map(([have, of]) => share({ have, of }))))"

    assert_equal [99.9, 100, 0.1, 0, 0], JSON.parse(IO.popen(['node', '--input-type=module', '-e', script], err: File::NULL, &:read))
  end

  def test_the_findings_do_not_round_up_to_all_either
    assert_equal ['99%', '100%', '50%'], [[3923, 3924], [3924, 3924], [1, 2]].map { Atlas::Health.send(:share, *it) }
  end
end

class AtlasWordDiffTest < Minitest::Test
  DIFF = File.expand_path('../public/js/memory/diff.js', __dir__)

  def diff(one, two)
    skip 'no node' unless system('which node', out: File::NULL)
    script = "import { wordDiff } from #{JSON.generate("file://#{DIFF}")}; console.log(JSON.stringify(wordDiff(#{JSON.generate(one)}, #{JSON.generate(two)})))"
    JSON.parse(IO.popen(['node', '--input-type=module', '-e', script], err: File::NULL, &:read))
  end

  def test_only_the_words_the_other_lacks_are_marked
    one, two = diff('The trial was registered on 24 May 2018.', 'the trial was registered on 9 November 2018')

    assert_equal(['24 May'], one.select { it['own'] }.map { it['text'] })
    assert_equal(['9 November'], two.select { it['own'] }.map { it['text'] })
    assert_equal 'The trial was registered on 24 May 2018.', one.map { it['text'] }.join
  end
end
