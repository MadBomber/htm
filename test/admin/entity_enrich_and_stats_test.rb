# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'htm/admin'
require 'minitest/mock'
require 'stringio'

# The entity step of `htm enrich`, entities in `htm db stats`, and
# propositions inheriting entities when the admin path extracts them
class EntityEnrichAndStatsTest < Minitest::Test
  include EntityTestSupport

  Enrich = HTM::Admin::EnrichCommands

  def test_process_entities_extracts_for_the_nodes_without_mentions
    memory = node('Globex signed')
    extract_globex

    counts = pending(memory) { Enrich.process_entities(out: StringIO.new) }

    assert_equal({ ok: 1, failed: 0 }, counts)
    assert_equal [named('Globex')], memory.entities.map(&:name)
  end

  def test_process_entities_runs_with_entity_extraction_off
    memory = node('Globex signed')
    extract_globex
    HTM.configure { |config| config.entity.enabled = false }

    pending(memory) { Enrich.process_entities(out: StringIO.new) }

    assert_equal 1, HTM::Models::NodeEntity.where(node_id: memory.id).count
  end

  def test_a_node_found_to_name_no_entity_no_longer_waits
    memory = node('Nothing named')
    waiting = -> { HTM::Admin::EntityCommands.nodes_awaiting_entities.where(id: memory.id).count }
    before = waiting.call

    counts = pending(memory) { Enrich.process_entities(out: StringIO.new) }

    assert_equal({ ok: 1, failed: 0 }, counts)
    assert_equal [1, 0], [before, waiting.call]
  end

  def test_a_node_whose_extraction_failed_still_waits
    memory = node('Globex signed')
    HTM.configure do |config|
      config.entity_extractor = ->(_text, _existing) { 'not json at all' }
      config.logger = Logger.new(IO::NULL)
    end

    counts = pending(memory) { Enrich.process_entities(out: StringIO.new) }

    assert_equal({ ok: 0, failed: 1 }, counts)
    assert_equal 1, HTM::Admin::EntityCommands.nodes_awaiting_entities.where(id: memory.id).count
  end

  def test_process_entities_counts_a_failed_extraction
    memory = node('Globex signed')

    counts = HTM::Jobs::GenerateEntitiesJob.stub(:rebuild, nil) { pending(memory) { Enrich.process_entities(out: StringIO.new) } }

    assert_equal({ ok: 0, failed: 1 }, counts)
  end

  def test_process_entities_reports_nothing_pending
    out = StringIO.new

    assert_nil pending(Struct.new(:id).new(-1)) { Enrich.process_entities(out:) }
    assert_match(/No pending entity extraction/i, out.string)
  end

  def test_the_process_all_step_is_skipped_while_entity_extraction_is_off
    out = StringIO.new
    memory = node('Globex signed')
    extract_globex
    HTM.configure { |config| config.entity.enabled = false }

    assert_nil pending(memory) { Enrich.process_enabled_entities(out:) }
    assert_equal "Skipping entity extraction: entity.enabled is off (`htm enrich process_entities` extracts them anyway)\n", out.string
    assert_empty memory.entities
  end

  def test_the_process_all_step_runs_while_entity_extraction_is_on
    memory = node('Globex signed')
    extract_globex
    HTM.configure { |config| config.entity.enabled = true }

    assert_equal({ ok: 1, failed: 0 }, pending(memory) { Enrich.process_enabled_entities(out: StringIO.new) })
  end

  def test_process_all_runs_the_entity_step_between_tags_and_propositions
    steps = []
    stubs = %i[process_embeddings process_tags process_enabled_entities process_propositions]
    run = stubs.reverse.reduce(-> { Enrich.process_all(out: StringIO.new) }) do |inner, step|
      -> { Enrich.stub(step, ->(out:) { (steps << step) && out }) { inner.call } }
    end

    run.call

    assert_equal stubs, steps
  end

  def test_enrich_stats_show_the_share_of_nodes_with_entities
    mention(node('Alice here'), entity('Alice Chen'))
    out = StringIO.new

    Enrich.stats(out:)

    assert_match(/^Nodes with entities: \d+ \(\d+\.\d%\)$/, out.string)
  end

  def test_enrich_stats_show_the_nodes_awaiting_entity_extraction
    out = StringIO.new

    HTM::Admin::EntityCommands.stub(:nodes_awaiting_entities, -> { HTM::Models::Node.where(id: node('Waiting').id) }) { Enrich.stats(out:) }

    assert_match(/^Nodes with entities: \d+ \(\d+\.\d%\)\nNodes awaiting entity extraction: 1 \(\d+\.\d%\)$/, out.string)
  end

  def test_entity_shares_label_the_two_counts
    shares = HTM::Admin::EntityCommands.stub(:nodes_with_entities, 4) do
      HTM::Admin::EntityCommands.stub(:nodes_awaiting_entities, -> { HTM::Models::Node.where(id: -1) }) { Enrich.entity_shares }
    end

    assert_equal({ 'Nodes with entities' => 4, 'Nodes awaiting entity extraction' => 0 }, shares)
  end

  def test_extract_propositions_hands_the_source_entities_to_the_propositions
    source = node('Alice joined Globex')
    alice = entity('Alice Chen')
    mention(source, alice, surface_text: 'Alice')
    robot = HTM::Models::Robot.create(name: "entity-enrich-#{@marker}")
    fact = "Alice works at Globex #{@marker}"

    created = HTM::PropositionService.stub(:extract, [fact]) { HTM::Admin.extract_propositions!(source, robot) }

    assert_equal 1, created
    assert_equal [alice.id], HTM::Models::Node.first(content: fact).entities.map(&:id)
  ensure
    robot&.destroy
  end

  def test_db_stats_count_the_entity_tables
    globex = entity('Globex', type: 'organization')
    mention(node('Globex signed'), globex)
    out = StringIO.new

    HTM::Admin::DatabaseCommands.stats(out:)

    assert_match(/^  entities +\d+  \(standing: \d+, merged: \d+\)$/, out.string)
    assert_match(/^  entity_aliases +\d+$/, out.string)
    assert_match(/^  node_entities +\d+  \(mentions on active nodes\)$/, out.string)
    assert_match(/Entities by type:\n(    \w+: \d+\n)*    organization: \d+/, out.string)
  end

  def test_entity_table_counts
    counts = { total: 3, merged: 1, aliases: 2, mentions: 9 }

    assert_equal [['entities', 4, '  (standing: 3, merged: 1)'], ['entity_aliases', 2, ''], ['node_entities', 9, '  (mentions on active nodes)']],
                 HTM::Admin::DatabaseCommands.entity_table_counts(counts)
  end

  private

  def extract_globex
    name = named('Globex')
    HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { [{ text: 'Globex', type: 'organization', canonical_name: name }] } }
  end

  # Run the block with +memory+ the only node waiting for entities
  def pending(memory, &)
    HTM::Admin::EntityCommands.stub(:nodes_awaiting_entities, -> { HTM::Models::Node.where(id: memory.id) }, &)
  end
end
