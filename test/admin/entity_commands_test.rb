# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'htm/admin'
require 'minitest/mock'
require 'stringio'

# The parts of HTM::Admin::EntityCommands that need no database
class EntityCommandsHelpersTest < Minitest::Test
  Commands = HTM::Admin::EntityCommands

  def test_parse_known_takes_the_type_after_the_last_colon
    assert_equal [{ name: 'Alice Chen', type: 'person' }, { name: 'Star Trek: Picard', type: 'product' }],
                 Commands.parse_known(['Alice Chen:person', ' Star Trek: Picard : product '])
    assert_empty Commands.parse_known(nil)
  end

  def test_parse_known_rejects_an_argument_without_a_name_or_a_type
    ['Alice', 'Alice:', ':person'].each do |pair|
      error = assert_raises(HTM::Admin::Error) { Commands.parse_known([pair]) }

      assert_equal "Error: --entities takes NAME:TYPE (got #{pair.inspect})", error.message
    end
  end

  def test_type_accepts_a_configured_type_in_any_case
    assert_equal 'Person', Commands.type!('Person', %w[person organization])
  end

  def test_type_names_the_configured_types_for_an_unknown_one
    error = assert_raises(HTM::Admin::Error) { Commands.type!('spaceship', %w[person organization]) }

    assert_equal 'Error: unknown entity type "spaceship"; the configured types are person, organization ' \
                 '(entity.types and entity.custom_types)', error.message
  end

  def test_find_tells_how_to_pick_one_of_several_entities
    shared = ->(_name, type:) { raise HTM::EntityError, '"Mercury" names 2 entities; name one by its id' unless type }

    HTM::EntityLookup.stub(:find!, shared) do
      error = assert_raises(HTM::Admin::Error) { Commands.find('Mercury') }

      assert_equal '"Mercury" names 2 entities; name one by its id, or pass --type TYPE', error.message
      assert_includes assert_raises(HTM::Admin::Error) { Commands.find('Mercury', option: '--entity-type') }.message,
                      'or pass --entity-type TYPE'
    end
  end

  def test_find_lets_an_unknown_entity_through
    HTM::EntityLookup.stub(:find!, ->(*, **) { raise HTM::NotFoundError, 'Entity not found: "Nobody"' }) do
      assert_equal 'Entity not found: "Nobody"', assert_raises(HTM::NotFoundError) { Commands.find('Nobody') }.message
    end
  end

  def test_by_type_orders_by_count_then_name
    rows = [{ entity_type: 'person', count: 2 }, { entity_type: 'product', count: 5 }, { entity_type: 'location', count: 2 }]

    assert_equal [['product', 5], ['location', 2], ['person', 2]], Commands.by_type(rows).to_a
  end

  def test_type_list
    assert_equal 'person 3, product 1', Commands.type_list({ 'person' => 3, 'product' => 1 })
    assert_equal 'none', Commands.type_list({})
  end

  def test_rebuild_plan_warns_about_llm_calls_and_hand_linked_mentions
    plan = Commands.rebuild_plan(12, 30).join("\n")

    assert_includes plan, 'Extract entities again for 12 nodes: one LLM call per node'
    assert_includes plan, 'Replace the 30 entity mentions stored now'
    assert_includes plan, 'Delete hand-linked mentions too (htm entities add, htm remember --entities)'
  end

  def test_extract_raises_when_the_job_failed
    HTM::Jobs::GenerateEntitiesJob.stub(:rebuild, nil) do
      error = assert_raises(HTM::Admin::Error) { Commands.extract!(Struct.new(:id).new(1)) }

      assert_equal 'entity extraction failed (the log says why)', error.message
    end
  end
end

# HTM::Admin::EntityCommands against the test database
class EntityCommandsDatabaseTest < Minitest::Test
  include EntityTestSupport

  Commands = HTM::Admin::EntityCommands

  def test_counts_follow_entities_merges_aliases_and_mentions
    before = Commands.counts
    alice = entity('Alice Chen')
    globex = entity('Globex', type: 'organization')
    globix = entity('Globix', type: 'organization')
    memory = node('Alice joined Globex')
    [alice, globex].each { mention(memory, it) }
    memory_of = HTM.new(robot_name: 'EntityCommandsTest')
    memory_of.merge_entities(globix, into: globex)
    memory_of.alias_entity(alice, named('Dr. Chen'))

    after = Commands.counts

    assert_equal([2, 1, 2], %i[total merged mentions].map { after[it] - before[it] })
    assert_equal 1, after[:aliases] - before[:aliases]
    assert_equal 1, after[:by_type]['person'] - before[:by_type].fetch('person', 0)
  end

  def test_merged_reference_is_an_id_unless_a_merged_entity_has_that_name
    assert_equal 12, Commands.merged_reference('12')
    assert_equal named('Globix'), Commands.merged_reference(named('Globix'))
  end

  def test_nodes_awaiting_entities_leaves_out_mentioning_nodes_and_propositions
    plain = node('Nothing named')
    naming = node('Alice here')
    mention(naming, entity('Alice Chen'))
    fact = proposition('A fact', plain)

    with = Commands.nodes_with_entities
    ids = Commands.nodes_awaiting_entities.where(id: [plain.id, naming.id, fact.id]).select_map(:id)

    assert_equal [plain.id], ids
    assert_operator with, :>=, 1
  end

  def test_nodes_awaiting_entities_leaves_out_the_nodes_extraction_has_examined
    fresh = node('Nothing named')
    examined = node('Nothing named either')
    HTM::EnrichmentStamp.mark(examined.id, :entities)

    assert_equal [fresh.id], Commands.nodes_awaiting_entities.where(id: [fresh.id, examined.id]).select_map(:id)
  end

  def test_extract_stores_what_the_extractor_names
    memory = node('Globex signed')
    name = named('Globex')
    HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { [{ text: 'Globex', type: 'organization', canonical_name: name }] } }

    assert_equal 1, Commands.extract!(memory)
    assert_equal [name], memory.entities.map(&:name)
  end

  def test_rebuild_aborts_without_a_yes
    out = StringIO.new
    memory = node('Alice here')
    mention(memory, entity('Alice Chen'))

    result = only(memory) { Commands::Console.new(input: StringIO.new("no\n"), out:).rebuild }

    assert_nil result
    assert_includes out.string, 'HTM Entities Rebuild'
    assert_includes out.string, 'Delete hand-linked mentions too'
    assert_includes out.string, 'one LLM call per node'
    assert_includes out.string, 'Aborted.'
    assert_equal 1, HTM::Models::NodeEntity.where(node_id: memory.id).count
  end

  def test_rebuild_replaces_hand_linked_mentions
    out = StringIO.new
    memory = node('Globex signed')
    mention(memory, entity('Alice Chen'))
    name = named('Globex')
    HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { [{ text: 'Globex', type: 'organization', canonical_name: name }] } }

    result = only(memory) { Commands::Console.new(assume_yes: true, out:).rebuild }

    assert_equal({ ok: 1, failed: 0 }, result)
    assert_equal [name], memory.entities.map(&:name)
    assert_includes out.string, 'Rebuild complete!'
    assert_includes out.string, 'Nodes processed: 1'
    refute_includes out.string, "Type 'yes'"
  end

  private

  # Run the block with +memory+ the only node a rebuild sees
  def only(memory, &) = HTM::Models::Node.stub(:not_extracted_propositions, -> { HTM::Models::Node.where(id: memory.id) }, &)
end
