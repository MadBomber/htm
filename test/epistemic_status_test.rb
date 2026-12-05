# frozen_string_literal: true

require_relative 'test_helper'
require 'htm/admin'
require 'securerandom'
require 'stringio'

# Epistemic status (#112): how each memory is known, its evidence and
# confidence, confirmation, and first-mention questions
class EpistemicStatusTest < Minitest::Test
  Actions = HTM::Robots::Actions

  def setup
    skip_without_database
    configure_htm_with_mocks
    @marker = "epistemic#{SecureRandom.hex(6)}"
    @htm = HTM.new(robot_name: "epistemic-#{@marker}")
  end

  def teardown
    return unless database_available? && @marker

    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "%#{@marker}%")).select_map(:id)
    HTM::Models::NodeTag.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    robot = HTM::Models::Robot.first(name: "epistemic-#{@marker}")
    HTM::Models::RobotNode.dataset.unfiltered.where(robot_id: robot.id).delete if robot
    robot&.delete
  end

  def test_remember_records_status_confidence_and_evidence
    seen  = remember('Alice was seen in Berlin', occurred_at: '2026-02-01')
    guess = remember('Alice lives in Berlin', status: :inferred, confidence: 0.6, evidence: [seen])

    node = HTM::Models::Node[guess]
    assert_equal ['inferred', 0.6], [node.epistemic_status, node.confidence.round(2)]
    assert_equal({ guess => [seen] }, HTM::Epistemics.evidence([guess]))
    assert_equal 'caller', HTM::Models::NodeLink.first(from_node_id: guess, kind: 'derived_from').process
    assert_equal 'asserted', HTM::Models::Node[seen].epistemic_status
  end

  def test_remember_rejects_bad_knowledge
    assert_raises(HTM::ValidationError) { remember('x', status: :rumor) }
    assert_raises(HTM::ValidationError) { remember('y', confidence: 1.5) }
    assert_raises(HTM::ValidationError) { remember('z', evidence: [999_999_999]) }
  end

  def test_recall_filters_by_status_and_confidence_and_annotates
    stated   = remember('Bob owns a red bicycle')
    inferred = remember('Bob probably cycles to work', status: :inferred, confidence: 0.4, evidence: [stated])
    guess    = remember('Bob might race the bicycle', status: :hypothesis, confidence: 0.9)

    assert_equal [stated].sort, recall_ids(status: %w[asserted extracted])
    assert_equal [inferred, guess].sort, recall_ids(status: 'inferred,hypothesis')
    assert_equal [guess, stated].sort, recall_ids(min_confidence: 0.5)

    row = recall_rows.find { it['id'] == inferred }
    assert_equal ['inferred', [stated], []], row.values_at('epistemic_status', 'evidence', 'conflicts')
  end

  def test_context_labels_say_how_each_memory_is_known
    stated = remember('Carol joined the team', occurred_at: '2026-01-05')
    guess  = remember('Carol leads the team', status: :inferred, confidence: 0.6, evidence: [stated],
                                              occurred_at: '2026-02-01')

    labels = HTM::Epistemics.labels([stated, guess])
    assert_equal '[stated 2026-01-05]', labels[stated]
    assert_equal "[inferred from ##{stated}, 2026-02-01, confidence 0.60]", labels[guess]
    assert_includes @htm.working_memory.assemble_context(strategy: :recent), "#{labels[guess]} Carol leads"
  end

  def test_confirm_upgrades_and_keeps_the_prior_status
    seen  = remember('Dave posted from Lisbon')
    guess = remember('Dave lives in Lisbon', status: :hypothesis, confidence: 0.3)
    said  = remember('Dave said he lives in Lisbon')

    result = @htm.confirm(guess, evidence: [said, seen], reason: 'he said so', confidence: 0.95)

    assert_equal({ node_id: guess, epistemic_status: 'asserted', prior_status: 'hypothesis', confidence: 0.95,
                   evidence: [said, seen] }, result)
    assert_equal 'asserted', HTM::Models::Node[guess].epistemic_status
    link = HTM::Models::NodeLink.first(from_node_id: said, to_node_id: guess, kind: 'confirms')
    assert_equal ['hypothesis', 'he said so'], [link.prior_status, link.reason]
    assert_raises(HTM::ValidationError) { @htm.confirm(guess, evidence: []) }
    assert_raises(HTM::ValidationError) { @htm.confirm(guess, evidence: [guess]) }
  end

  def test_first_mention_is_not_established_when_indirect_evidence_is_earlier
    direct   = remember('Eve founded Quillcorp', occurred_at: '2026-03-01')
    indirect = remember('Eve likely founded Quillcorp', status: :inferred, evidence: [direct],
                                                         occurred_at: '2025-06-01')

    answer = @htm.first_mention("Quillcorp #{@marker}")

    refute answer[:established]
    assert_equal direct, answer[:earliest_direct][:node_id]
    assert_equal([indirect], answer[:earlier_indirect].map { it[:node_id] })
    assert_equal Time.local(2025, 6, 1), answer[:earliest_known]
    assert_equal 2, answer[:matches]
  end

  def test_first_mention_is_established_by_the_earliest_direct_match
    early = remember('Frank planted the oak', occurred_at: '2024-04-01')
    remember('Frank planted the oak, they say', status: :hypothesis, occurred_at: '2025-01-01')

    answer = @htm.first_mention("oak #{@marker}")

    assert answer[:established]
    assert_equal early, answer[:earliest_direct][:node_id]
    assert_empty answer[:earlier_indirect]
  end

  def test_a_weaker_node_cannot_retire_a_stated_one_through_the_robot_tool
    stated = remember('Gina works at Acme')
    guess  = remember('Gina works at Initech', status: :inferred)

    error = assert_raises(ArgumentError) do
      Actions.supersede_node(stale_id: stated, current_id: guess, reason: 'newer', allow_weaker: false)
    end
    assert_match(/cannot retire/, error.message)
    Actions.supersede_node(stale_id: guess, current_id: stated, reason: 'stated wins', allow_weaker: false)
    assert HTM::Models::Node.with_deleted[guess].deleted?
  end

  def test_record_conflict_links_both_nodes
    one = remember('Hank was born in 1980')
    two = remember('Hank was born in 1982')

    assert_equal({ conflict: [one, two] }, Actions.record_conflict(node_ids: [one, two], reason: 'birth year'))
    assert_equal({ one => [two], two => [one] }, HTM::Epistemics.conflicts([one, two]))
    assert_raises(ArgumentError) { Actions.record_conflict(node_ids: [one], reason: 'x') }
  end

  def test_merge_rewrite_is_inferred_from_the_merged_nodes
    keep = remember('Ivy likes tea', confidence: 0.9)
    drop = remember('Ivy enjoys tea', confidence: 0.7)

    Actions.merge_nodes(keep_id: keep, drop_ids: [drop], content: "Ivy likes and enjoys tea #{@marker}")

    node = HTM::Models::Node[keep]
    assert_equal ['inferred', 0.7], [node.epistemic_status, node.confidence.round(2)]
    assert_includes HTM::Epistemics.evidence([keep])[keep], drop
  end

  def test_archive_digest_is_inferred_from_what_it_archives
    nodes = [remember('Jack fixed the sink'), remember('Jack fixed the roof')]

    digest = Actions.archive_nodes(htm: @htm, node_ids: nodes, summary: "Jack did house repairs #{@marker}",
                                   confidence: 0.8)[:digest]

    assert_equal ['inferred', 0.8], [HTM::Models::Node[digest].epistemic_status, HTM::Models::Node[digest].confidence.round(2)]
    assert_equal nodes.sort, HTM::Epistemics.evidence([digest])[digest]
  end

  def test_propositions_scope_is_extracted_nodes_without_a_file
    fact  = HTM::Models::Node.create(content: "Kim is tall #{@marker}", token_count: 3, epistemic_status: 'extracted')
    plain = remember('Kim is kind')

    scope = HTM::Models::Node.propositions.where(Sequel[:nodes][:id] => [fact.id, plain]).select_map(Sequel[:nodes][:id])
    assert_equal [fact.id], scope
    assert HTM::Models::Node[fact.id].proposition?
  end

  def test_cli_consoles_confirm_and_answer_first_mention
    seen  = remember('Lena moved to Oslo', occurred_at: '2026-05-01')
    guess = remember('Lena moved to Oslo early', status: :inferred, evidence: [seen], occurred_at: '2026-01-01')

    text = console(:Search).first_mention("Oslo #{@marker}") && @out.string
    assert_includes text, 'First mention NOT established.'
    assert_includes text, "[#{guess}] inferred (from ##{seen})"

    console(:Edit).confirm(guess, evidence: [seen])
    assert_includes @out.string, "Confirmed node #{guess} (was inferred) by ##{seen}"
  end

  def test_mcp_tools_carry_knowledge
    require_relative '../lib/htm/mcp/server'
    HTM::MCP::Session.attach_logger(Logger.new(IO::NULL))
    HTM::MCP::Session.instance_variable_set(:@htm_instance, nil)
    HTM::MCP::Session.set_robot("epistemic-#{@marker}")

    seen = mcp(HTM::MCP::RememberTool, content: "Mia flew to Rome #{@marker}", occurred_at: '2026-04-01')['node_id']
    guess = mcp(HTM::MCP::RememberTool, content: "Mia lives in Rome #{@marker}", status: 'hypothesis',
                                        confidence: 0.4, evidence: [seen], occurred_at: '2026-01-01')
    assert_equal ['hypothesis', 0.4, [seen]], guess.values_at('epistemic_status', 'confidence', 'evidence')

    recall = mcp(HTM::MCP::RecallTool, query: "Rome #{@marker}", strategy: 'fulltext', status: ['hypothesis'])
    assert_equal([guess['node_id']], recall['results'].map { it['id'] })
    assert_equal [seen], recall['results'].first['evidence']

    mention = mcp(HTM::MCP::FirstMentionTool, query: "Rome #{@marker}")
    assert_equal [false, seen], [mention['established'], mention['earliest_direct']['node_id']]

    confirmed = mcp(HTM::MCP::ConfirmTool, node_id: guess['node_id'], evidence: [seen], reason: 'checked')
    assert_equal %w[asserted hypothesis], confirmed.values_at('epistemic_status', 'prior_status')
    node = mcp(HTM::MCP::GetNodeTool, node_id: guess['node_id'])['node']
    assert_equal ['asserted', [seen]], node.values_at('epistemic_status', 'evidence')
    refute mcp(HTM::MCP::ConfirmTool, node_id: guess['node_id'], evidence: [])['success']
  end

  private

  def mcp(tool, **) = JSON.parse(tool.new.call(**))

  def remember(text, **)
    @htm.remember("#{text} #{@marker}", **)
  end

  def recall_rows(**)
    @htm.recall(@marker, strategy: :fulltext, limit: 50, raw: true, **)
  end

  def recall_ids(**) = recall_rows(**).map { it['id'] }.sort

  def console(name)
    @out = StringIO.new
    HTM::Admin::MemoryCommands.const_get(name).new(memory: @htm, out: @out)
  end
end
