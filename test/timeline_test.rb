# frozen_string_literal: true

require_relative 'test_helper'
require 'htm/admin'
require 'securerandom'
require 'stringio'

# Memory timelines (#111): node_links, supersede history, recall with history
class TimelineTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks
    # Random letters with no shared prefix: fulltext search fuzzy-matches by
    # trigram, so a common prefix ("timeline...") would find nodes another
    # run left behind
    @marker = SecureRandom.alphanumeric(16).downcase
    @htm = HTM.new(robot_name: "timeline-#{@marker}")
  end

  def teardown
    return unless database_available? && @marker

    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "%#{@marker}%")).select_map(:id)
    HTM::Models::NodeTag.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    robot = HTM::Models::Robot.first(name: "timeline-#{@marker}")
    HTM::Models::RobotNode.dataset.unfiltered.where(robot_id: robot.id).delete if robot
    robot&.delete
  end

  def test_remove_then_restore_keeps_both_transitions_in_order
    present = remember('Alice has a cat', valid_from: '2026-01-01')
    absent  = remember('Alice has no cat', valid_from: '2026-03-01', supersedes: [present], reason: 'cat ran away',
                                           transition: 'removed')
    back    = remember('Alice has a cat again', valid_from: '2026-06-01', supersedes: [absent], reason: 'cat came home',
                                                transition: 'restored')

    entries = only_history(back)[:entries]
    transitions = entries.select { it[:type] == 'transition' }

    assert_equal([present, absent, back], entries.select { it[:type] == 'state' }.map { it[:node_id] })
    assert_equal(%w[superseded superseded current], entries.select { it[:type] == 'state' }.map { it[:status] })
    assert_equal([['removed', 'cat ran away'], ['restored', 'cat came home']], transitions.map { it.values_at(:transition, :reason) })
    assert_equal([[absent, present], [back, absent]], transitions.map { it.values_at(:node_id, :replaces) })
    assert_equal Time.local(2026, 3, 1), transitions.first[:at]
  end

  def test_superseded_nodes_leave_recall_and_end_their_validity
    old = remember('Alice lives in Paris')
    remember('Alice lives in Berlin', supersedes: [old], reason: 'moved')

    stale = HTM::Models::Node.with_deleted[old]
    assert stale.deleted?
    refute_nil stale.valid_until
    refute_includes recall_ids, old
  end

  def test_supersede_is_atomic
    assert_raises(HTM::ValidationError) { remember('Alice lives in Rome', supersedes: [999_999_999]) }

    assert_empty HTM::Models::Node.with_deleted.where(Sequel.like(:content, "%Rome%#{@marker}%")).all
  end

  def test_remember_rejects_a_bad_transition
    old = remember('Alice lives in Paris')

    assert_raises(HTM::ValidationError) { remember('Alice lives in Oslo', supersedes: [old], transition: 'teleported') }
  end

  def test_remembering_superseded_text_again_creates_a_new_state
    first  = remember('The build is green')
    red    = remember('The build is red', supersedes: [first], transition: 'changed')
    second = remember('The build is green', supersedes: [red], transition: 'changed')

    refute_equal first, second, 'the retired state stays in history'
    assert_equal [first, red, second], only_history(second)[:node_ids]
  end

  def test_a_plainly_forgotten_node_is_revived_by_remembering_it
    id = remember('A forgettable fact')
    @htm.forget(id)

    assert_equal id, remember('A forgettable fact')
  end

  def test_restore_refuses_when_the_content_is_active_again
    first = remember('Deploys run on Fridays')
    red = remember('Deploys run on Mondays', supersedes: [first])
    remember('Deploys run on Fridays', supersedes: [red])

    assert_raises(HTM::ValidationError) { @htm.restore(first) }
  end

  def test_cycles_do_not_hang
    a = remember('cycle a')
    b = remember('cycle b')
    HTM::Models::NodeLink.link(from: a, to: b, kind: 'supersedes')
    HTM::Models::NodeLink.link(from: b, to: a, kind: 'supersedes')

    assert_equal [a, b].sort, HTM::Timeline.walk([a]).keys.sort
    assert_equal 1, @htm.timeline(a).size
  end

  def test_timeline_by_query_groups_matches_into_histories
    old = remember('Bob works at Acme')
    remember('Bob works at Initech', supersedes: [old])
    remember('Carol likes tea')

    histories = @htm.timeline(@marker, limit: 5)

    assert_equal 2, histories.size
    assert_equal [2, 1], histories.map { it[:node_ids].size }.sort.reverse
  end

  def test_recall_with_history_labels_earlier_states
    old = remember('Alice lives in Paris')
    new = remember('Alice lives in Berlin', supersedes: [old], reason: 'moved', transition: 'changed')

    rows = @htm.recall("Alice #{@marker}", strategy: :fulltext, raw: true, include_history: true)
    by_id = rows.to_h { [it['id'], it] }

    assert_equal 'current', by_id.fetch(new)['status']
    assert_equal 'superseded', by_id.fetch(old)['status']
    assert_match(/\(superseded by ##{new} on \d{4}-\d\d-\d\d, changed: moved\)/, by_id[old]['history_note'])
    assert_operator rows.index(by_id[new]), :<, rows.index(by_id[old])

    text = @htm.recall("Alice #{@marker}", strategy: :fulltext, include_history: true)
    assert(text.any? { it.start_with?("(superseded by ##{new}") })
  end

  def test_working_memory_context_notes_retired_nodes
    old = remember('Alice lives in Paris')
    @htm.working_memory.add(old, "Alice lives in Paris #{@marker}", token_count: 5)
    HTM::Models::NodeLink.link(from: remember('Alice lives in Lima'), to: old, kind: 'supersedes', reason: 'moved')
    HTM::Models::Node[old].soft_delete!

    context = @htm.working_memory.assemble_context(strategy: :recent)

    assert_match(/\(superseded by #\d+ on [\d-]+: moved\) Alice lives in Paris/, context)
  end

  def test_search_console_prints_a_timeline_and_show_prints_links
    old = remember('Dave drives a van')
    new = remember('Dave drives a bike', supersedes: [old], reason: 'sold the van', transition: 'changed')
    out = StringIO.new

    console(:Search, out).timeline(new.to_s)
    assert_match(/-> ##{new} supersedes ##{old} \(changed\): sold the van/, out.string)

    out = StringIO.new
    console(:Search, out).show(old)
    assert_match(/Status\s+superseded/, out.string)
    assert_match(/Links\s+##{new} supersedes ##{old} \(changed: sold the van\)/, out.string)
  end

  def test_edit_console_remembers_with_supersedes
    old = remember('Eve uses vim')
    entry = console(:Edit, StringIO.new).remember("Eve uses emacs #{@marker}", supersedes: [old], transition: 'changed')

    assert_equal [old], entry[:superseded]
    assert_equal 'superseded', HTM::NodeView.node_status(HTM::Models::Node.with_deleted[old])
  end

  def test_mcp_tools_expose_history
    require_relative '../lib/htm/mcp/server'
    HTM::MCP::Session.attach_logger(Logger.new(IO::NULL))
    HTM::MCP::Session.instance_variable_set(:@htm_instance, nil)
    HTM::MCP::Session.set_robot("timeline-#{@marker}")

    old = mcp(HTM::MCP::RememberTool, content: "Frank lives in Rome #{@marker}")['node_id']
    stored = mcp(HTM::MCP::RememberTool, content: "Frank lives in Oslo #{@marker}", supersedes: [old], reason: 'moved',
                                         transition: 'changed')
    new = stored['node_id']

    assert_equal [old], stored['superseded']
    timeline = mcp(HTM::MCP::TimelineTool, node_id: old)
    assert_equal([[old, new]], timeline['histories'].map { it['node_ids'] })
    recall = mcp(HTM::MCP::RecallTool, query: "Frank #{@marker}", strategy: 'fulltext', include_history: true)
    mine = recall['results'].select { it['content'].include?(@marker) }
    assert_equal(%w[current superseded], mine.map { it['status'] })
    node = mcp(HTM::MCP::GetNodeTool, node_id: old)['node']
    assert_equal 'superseded', node['status']
    assert_equal([{ 'kind' => 'supersedes', 'from' => new, 'to' => old }],
                 node['links'].map { it.slice('kind', 'from', 'to') })
    refute mcp(HTM::MCP::TimelineTool)['success']
  end

  private

  def remember(text, **) = @htm.remember("#{text} #{@marker}", **)

  def recall_ids = @htm.recall(@marker, strategy: :fulltext, raw: true).map { it['id'] }

  def only_history(id)
    histories = @htm.timeline(id)
    assert_equal 1, histories.size
    histories.first
  end

  def console(name, out) = HTM::Admin::MemoryCommands.const_get(name).new(memory: @htm, out:)

  def mcp(tool, **) = JSON.parse(tool.new.call(**))
end
