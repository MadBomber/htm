# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'minitest/mock'
require 'timeout'
require 'tmpdir'

# What happens to the propositions of a memory that is forgotten, restored
# or purged (issue #183)
class ForgettingTest < Minitest::Test
  include EntityTestSupport

  # Records the SQL statements of the connections it is added to
  class StatementLog
    attr_reader :statements

    def initialize = @statements = []
    def info(message) = @statements << message
    def debug(_message) = nil
    def warn(message) = info(message)
    def error(message) = info(message)
  end

  def setup
    super
    @htm = HTM.new(robot_name: named('forgetting'))
    @facts = {}
    HTM.configure do |config|
      config.proposition.enabled = true
      config.proposition_extractor = ->(text) { @facts.fetch(text, []) }
    end
  end

  def teardown
    super
    HTM::Models::Robot.where(Sequel.like(:name, "%#{@marker}%")).delete if database_available? && @marker
  end

  # Soft delete and restore

  def test_forget_takes_the_propositions_and_restore_brings_them_back
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')

    assert @htm.forget(source)
    refute active?(source)
    refute active?(fact)
    assert_equal deleted_at(source), deleted_at(fact)
    assert_empty HTM::Models::RobotNode.where(node_id: [source, fact]).all

    @htm.restore(source)
    assert active?(source)
    assert active?(fact)
    assert_equal 2, HTM::Models::RobotNode.where(node_id: [source, fact]).count
  end

  def test_a_forgotten_proposition_leaves_cached_searches_and_working_memory
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    assert_includes recalled('door code'), fact
    assert_equal [source, fact], @htm.working_memory.held([source, fact])

    @htm.forget(source)

    assert_empty recalled('door code') & [source, fact]
    assert_empty @htm.working_memory.held([source, fact])
    assert_empty HTM::Models::RobotNode.in_working_memory.where(node_id: [source, fact]).all
  end

  def test_no_robot_keeps_a_forgotten_proposition_in_working_memory
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    other = HTM.new(robot_name: named('group member'))
    HTM::RobotGroup::WorkingMemoryLedger.flag([other.robot_id], [source, fact])

    @htm.forget(source)

    assert_empty HTM::RobotGroup::WorkingMemoryLedger.node_ids_for(other.robot_id)
  end

  def test_a_proposition_stays_while_another_live_memory_yields_it
    first, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    second, same = remember('Remember that 4471 opens my door', 'The door code of the user is 4471')
    assert_equal fact, same

    @htm.forget(first)
    assert active?(fact)

    @htm.forget(second)
    refute active?(fact)

    @htm.restore(first)
    refute active?(fact), 'it was forgotten with the second memory, not with the first'
    @htm.restore(second)
    assert active?(fact)
  end

  def test_a_proposition_also_remembered_directly_stays
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    assert_equal fact, @htm.remember(named('The door code of the user is 4471'))

    @htm.forget(source)
    assert active?(fact)
    @htm.forget(source, soft: false, confirm: :confirmed)
    assert active?(fact)
  end

  def test_a_node_that_cites_the_memory_as_evidence_stays
    source, = remember('My door code is 4471', 'The door code of the user is 4471')
    conclusion = @htm.remember(named('The user has a keypad'), status: :extracted, evidence: [source])

    @htm.forget(source)

    assert active?(conclusion)
  end

  def test_forgetting_twice_is_harmless
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    @htm.forget(source)
    first_time = deleted_at(source)

    assert @htm.forget(source)
    assert_equal first_time, deleted_at(source)
    @htm.restore(source)
    assert active?(fact)
  end

  def test_a_proposition_forgotten_by_itself_is_restored_by_itself
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    [source, fact].each { @htm.forget(it) }

    @htm.restore(source)
    refute active?(fact)
    @htm.restore(fact)
    assert active?(fact)
  end

  def test_restore_skips_a_proposition_whose_content_is_active_elsewhere
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    @htm.forget(source)
    twin = node('The door code of the user is 4471').id

    @htm.restore(source)

    assert active?(source)
    assert active?(twin)
    refute active?(fact)
  end

  # forget_content and forget_entity

  def test_forget_content_lists_matches_and_each_can_be_restored
    source, fact, other = remember('My door code is 4471', 'The door code of the user is 4471', 'The user has a keypad')

    assert_equal [source, fact].sort, @htm.forget_content(named('4471')).sort
    refute active?(other)

    [source, fact].each { @htm.restore(it) }
    assert_equal [source, fact, other].sort, active([source, fact, other]).sort
  end

  def test_forget_content_deletes_a_source_and_its_matching_proposition_for_good
    source, fact, other = remember('My door code is 4471', 'The door code of the user is 4471', 'The user has a keypad')

    assert_equal [source, fact].sort, @htm.forget_content(named('4471'), soft: false, confirm: :confirmed).sort
    assert_empty stored([source, fact, other])
  end

  def test_forget_entity_takes_propositions_that_do_not_name_it
    alice = entity('Alice')
    source, fact, other = remember('Alice said her code is 4471', 'Alice has the code 4471', 'The keypad code is 4471')
    [source, fact].each { mention(HTM::Models::Node[it], alice) }

    ids = @htm.forget_entity(alice, confirm: :confirmed)
    assert_equal [source, fact].sort, ids.sort
    refute active?(other)
    assert_empty @htm.working_memory.held([source])

    ids.each { @htm.restore(it) }
    assert_equal [source, fact, other].sort, active([source, fact, other]).sort
  end

  # Permanent delete and purge

  def test_a_permanent_delete_takes_the_propositions
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')

    @htm.forget(source, soft: false, confirm: :confirmed)

    assert_empty stored([source, fact])
  end

  def test_a_soft_deleted_memory_can_be_deleted_for_good
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    @htm.forget(source)

    @htm.forget(source, soft: false, confirm: :confirmed)

    assert_empty stored([source, fact])
  end

  def test_two_sources_deleted_for_good_one_after_the_other_leave_nothing
    first, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    second, = remember('Remember that 4471 opens my door', 'The door code of the user is 4471')

    @htm.forget(first, soft: false, confirm: :confirmed)
    assert active?(fact)
    assert_equal 1, HTM::Models::Node[fact].restated_count

    @htm.forget(second, soft: false, confirm: :confirmed)
    assert_empty stored([fact])
  end

  def test_a_permanent_delete_keeps_what_restoring_another_source_would_revive
    first, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    second, = remember('Remember that 4471 opens my door', 'The door code of the user is 4471')
    @htm.forget(first)
    @htm.forget(second)

    @htm.forget(first, soft: false, confirm: :confirmed)
    @htm.restore(second)

    assert active?(fact)
  end

  def test_purge_takes_the_propositions_forgotten_with_their_source
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    kept, shared = remember('The garage code is 9', 'The garage of the user has the code 9')
    gone, = remember('Code 9 opens the garage', 'The garage of the user has the code 9')
    [source, gone].each { backdate(it) }

    @htm.purge_deleted(older_than: Time.now - (9 * 86_400), confirm: :confirmed)

    assert_empty stored([source, fact, gone])
    assert active?(shared)
    @htm.forget(kept)
    refute active?(shared), 'the purged source no longer counts as a statement'
  end

  # Merged, archived and superseded nodes

  def test_the_propositions_of_a_merged_duplicate_go_with_the_node_that_absorbed_it
    duplicate, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    keep, = remember('My front door code is 4471')
    merge(keep, duplicate)
    assert active?(fact)

    @htm.forget(keep)
    refute active?(fact)
    @htm.restore(keep)
    assert active?(fact)
  end

  def test_a_merged_source_still_supports_its_proposition
    duplicate, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    other, = remember('Remember that 4471 opens my door', 'The door code of the user is 4471')
    keep, = remember('My front door code is 4471')
    merge(keep, duplicate)

    @htm.forget(other)

    assert active?(fact)
  end

  def test_a_merged_proposition_has_the_sources_of_both
    first, absorbed = remember('My door code is 4471', 'The door code is 4471')
    second, fact = remember('Remember that 4471 opens my door', 'The door code of the user is 4471')
    merge(fact, absorbed)

    @htm.forget(second)
    assert active?(fact)
    @htm.forget(first)
    refute active?(fact)
  end

  def test_purging_merged_rows_does_not_lose_track_of_the_propositions
    duplicate, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    keep, absorbed = remember('My front door code is 4471', 'The code of the front door is 4471')
    merge(keep, duplicate)
    merge(fact, absorbed)
    HTM.db[:nodes].where(id: [duplicate, absorbed]).update(deleted_at: Time.now - (10 * 86_400))
    @htm.purge_deleted(older_than: Time.now - (9 * 86_400), confirm: :confirmed)
    assert_empty stored([duplicate, absorbed])
    assert active?(fact)

    @htm.forget(keep)

    refute active?(fact)
  end

  def test_superseding_a_memory_leaves_its_propositions
    source, fact = remember('My door code is 4471', 'The door code of the user is 4471')

    @htm.remember(named('My door code is 5000'), supersedes: source)

    assert active?(fact)
  end

  # File chunks follow the same rule

  def test_unloading_a_file_leaves_what_else_supports_a_proposition
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'codes.md')
      text = named('The door code is 4471 and the garage code is 9')
      File.write(path, text)
      @facts[text] = [named('The door code of the user is 4471'), named('The garage code of the user is 9')]
      @htm.load_file(path)
      door, garage = @facts[text].map { HTM::Models::Node.find_by_content(it).id }
      @htm.remember(named('The garage code of the user is 9'))
      recalled('door code')

      @htm.unload_file(path)

      refute active?(door)
      assert active?(garage)
      assert_equal [garage], @htm.working_memory.held([door, garage])
    end
  end

  # The propositions job

  def test_a_memory_forgotten_during_extraction_gets_its_propositions_only_once_restored
    source, = remember('My door code is 4471')
    fact = named('The door code of the user is 4471')
    HTM::EnrichmentStamp.clear(source, :propositions)
    forget = -> { @htm.forget(source) }
    HTM.config.proposition_extractor = ->(_text) { [fact].tap { forget.call } }

    assert_empty(enqueued { propose(source) })
    refute active?(source)
    assert_nil HTM::Models::Node.with_deleted.first(content: fact)

    @htm.restore(source)
    forget = -> {}
    propose(source)
    assert HTM::Models::Node.find_by_content(fact)
  end

  def test_a_forget_waits_for_a_proposition_being_stored_and_takes_it
    source = HTM::Models::Node[remember('My door code is 4471').first]
    stored = Queue.new
    go_on  = Queue.new
    job = Thread.new do
      # the locks last until the outer transaction ends
      HTM.db.transaction do
        stored << store_proposition('The door code is 4471', source) { nil }.id
        go_on.pop
      end
    end
    fact = Timeout.timeout(10) { stored.pop }
    forget = Thread.new { @htm.forget(source.id) }
    Timeout.timeout(10) { sleep 0.01 until merge_lock_awaited? }
    go_on << true
    [job, forget].each { it.join(10) }

    refute active?(source.id)
    refute active?(fact)
  ensure
    go_on&.push(true)
  end

  def test_a_job_that_waited_for_a_forget_stores_nothing
    source = HTM::Models::Node[remember('My door code is 4471').first]
    text = named('The door code is 4471')
    job = nil
    HTM.db.transaction do
      HTM::Forgetting.soft([source.id])
      job = Thread.new { HTM::Jobs::GeneratePropositionsJob.store_proposition(text, source:, robot_id: @htm.robot_id) { flunk } }
      Timeout.timeout(10) { sleep 0.01 until merge_lock_awaited? }
    end

    assert_nil job.value
    assert_nil HTM::Models::Node.with_deleted.first(content: text)
  end

  # Whoever waits for the merge lock holds no text: a job that has the merge
  # lock may be waiting for that text (see HTM::NodeMerge.lock_shared)
  def test_the_merge_lock_is_taken_before_the_lock_on_a_text
    source, = remember('My door code is 4471')
    forgotten, = remember('The gate code is 9')
    @htm.forget(forgotten)
    HTM::EnrichmentStamp.clear(source, :propositions)
    @facts[named('My door code is 4471')] = [named('The door code is 4471')]

    {
      'The door code is 4471' => -> { propose(source) },
      'The shed code is 12' => -> { store_proposition('The shed code is 12', HTM::Models::Node[source]) { nil } },
      'The gate code is 9' => -> { @htm.remember(named('The gate code is 9')) }
    }.each { |text, store| assert waits_without_text?(text, &store), text }
    assert active?(forgotten)
  end

  def test_the_block_gets_a_new_proposition_after_the_commit
    source = HTM::Models::Node[remember('My door code is 4471').first]
    seen = []

    fact = store_proposition('The door code is 4471', source) { seen << [it.id, HTM.db.in_transaction?] }
    assert_equal [[fact.id, false]], seen

    assert_nil(store_proposition('The door code is 4471', source) { flunk })
    @htm.forget(fact.id)
    assert_equal fact.id, store_proposition('The door code is 4471', source) { flunk }.id
  end

  def test_an_error_in_the_block_leaves_the_proposition_stored
    source = HTM::Models::Node[remember('My door code is 4471').first]

    assert_raises(HTM::EmbeddingError) do
      store_proposition('The door code is 4471', source) { raise HTM::EmbeddingError, 'no model' }
    end

    fact = HTM::Models::Node.find_by_content(named('The door code is 4471'))
    @htm.forget(source.id)
    refute active?(fact.id)
  end

  def test_a_revived_proposition_counts_its_new_source_only
    first, fact = remember('My door code is 4471', 'The door code of the user is 4471')
    second, = remember('Remember that 4471 opens my door', 'The door code of the user is 4471')
    [first, second].each { @htm.forget(it) }

    third, same = remember('4471 is what I type at the door', 'The door code of the user is 4471')
    assert_equal fact, same
    assert_equal 1, HTM::Models::Node[fact].restated_count

    @htm.forget(third)
    refute active?(fact)
  end

  # Cost

  def test_the_number_of_statements_does_not_grow_with_the_propositions
    [false, true].each do |permanent|
      few, many = [1, 12].map do |size|
        texts = Array.new(size) { "Fact number #{it} of #{size} #{permanent} is stored" }
        source, = remember("A memory with #{size} facts #{permanent}", *texts)
        statements { @htm.forget(source, soft: !permanent, confirm: :confirmed) }
      end
      assert_equal few, many
    end
  end

  private

  # Remembers +text+, whose propositions are +facts+
  #
  # @return [Array<Integer>] the id of the memory and of each proposition
  def remember(text, *facts)
    @facts[named(text)] = facts.map { named(it) }
    [@htm.remember(named(text)), *facts.map { HTM::Models::Node.find_by_content(named(it)).id }]
  end

  def store_proposition(text, source, &)
    HTM::Jobs::GeneratePropositionsJob.store_proposition(named(text), source:, robot_id: @htm.robot_id, &)
  end

  def propose(id) = HTM::Jobs::GeneratePropositionsJob.perform(node_id: id, robot_id: @htm.robot_id)

  # The jobs enqueued while the block runs
  def enqueued(&)
    jobs = []
    HTM::JobAdapter.stub(:enqueue, ->(job, **) { jobs << job }, &)
    jobs
  end

  # Runs the block on another connection while this one holds the merge lock
  #
  # @return [Boolean] whether nobody holds +text+ while the block waits
  def waits_without_text?(text, &)
    key = "htm:node:#{HTM::Models::Node.generate_content_hash(named(text))}"
    storing = nil
    free = HTM.db.transaction do
      HTM::NodeMerge.lock
      storing = Thread.new(&)
      Timeout.timeout(10) { sleep 0.01 until merge_lock_awaited? }
      HTM.db.get(Sequel.lit('pg_try_advisory_xact_lock(hashtextextended(?, 0))', key))
    end
    assert storing.join(10), 'the block is still waiting'
    storing.value
    free
  end

  def merge(keep, drop)
    HTM::Robots::Actions.merge_nodes(keep_id: keep, drop_ids: [drop])
  end

  def active?(id) = !HTM::Models::Node.where(id:).empty?

  def active(ids) = HTM::Models::Node.where(id: ids).select_map(:id)

  def deleted_at(id) = HTM.db[:nodes].where(id:).get(:deleted_at)

  def stored(ids) = HTM.db[:nodes].where(id: ids).select_map(:id)

  def recalled(topic)
    @htm.recall("#{topic} #{@marker}", raw: true).map { it['id'] }
  end

  # Forgets +id+, ten days ago
  def backdate(id)
    @htm.forget(id)
    HTM.db[:nodes].where(deleted_at: deleted_at(id)).update(deleted_at: Time.now - (10 * 86_400))
  end

  def merge_lock_awaited?
    database = HTM.db[:pg_database].where(datname: Sequel.function(:current_database)).select(:oid)
    HTM.db[:pg_locks].where(locktype: 'advisory', objid: HTM::NodeMerge::LOCK_KEY, granted: false, database:).any?
  end

  def statements
    log = StatementLog.new
    HTM.db.loggers << log
    yield
    log.statements.size
  ensure
    HTM.db.loggers.delete(log)
  end
end
