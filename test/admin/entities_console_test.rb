# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'htm/admin'
require 'json'
require 'stringio'

# The text of the entity commands (HTM::Admin::MemoryCommands::EntityLines), without a database
class EntityLinesTest < Minitest::Test
  Lines = HTM::Admin::MemoryCommands::EntityLines

  ALICE = { id: 7, name: 'Alice Chen', type: 'person', aliases: ['Dr. Chen'], mention_count: 2,
            first_seen_at: '2026-01-05T00:00:00Z', last_seen_at: '2026-02-10T00:00:00Z' }.freeze

  def test_labels
    assert_equal 'Alice Chen (person)', Lines.label(ALICE)
    assert_equal 'Alice Chen (person, #7)', Lines.full_label(ALICE)
    assert_equal 'Alice Chen (person), Globex (organization)', Lines.names([ALICE, { name: 'Globex', type: 'organization' }])
    assert_nil Lines.names([])
    assert_nil Lines.names(nil)
  end

  def test_memories_counts_in_words
    assert_equal '1 memory', Lines.memories(1)
    assert_equal '0 memories', Lines.memories(0)
  end

  def test_table_has_a_heading_and_a_row_per_entity
    heading, row = Lines.table([ALICE])

    assert_match(/\A\s+ID\s+Memories\s+Type\s+Last seen\s+Name\z/, heading)
    assert_match(/\A\s+7\s+2\s+person\s+\S+ \S+\s+Alice Chen \(Dr\. Chen\)\z/, row)
    assert_equal ['No entities.'], Lines.table([])
  end

  def test_pairs_leave_out_what_is_not_known
    assert_equal ['Also known as', 'Mentioned in', 'First seen', 'Last seen'], Lines.pairs(ALICE).keys
    assert_equal({ 'Mentioned in' => '0 memories' }, Lines.pairs({ aliases: [], mention_count: 0 }))
  end

  def test_report_pairs_tell_soft_deleted_memories_apart
    pairs = Lines.report_pairs({ entity: ALICE, counts: { nodes: 2, deleted_nodes: 1, mentions: 4 } })

    assert_equal '2 active, 1 soft-deleted (stored until purged; see htm deleted)', pairs['Memories']
    assert_equal '4', pairs['Mentions']
    refute_includes pairs.keys, 'Mentioned in'
    assert_equal '2 active', Lines.report_pairs({ entity: ALICE, counts: { nodes: 2, deleted_nodes: 0, mentions: 2 } })['Memories']
  end

  def test_related
    assert_equal ['       3  Globex (organization)'], Lines.related([{ name: 'Globex', type: 'organization', weight: 3 }])
    assert_equal ['  None.'], Lines.related([])
  end

  def test_entry_lines
    assert_equal ['    entities: Alice Chen (person)', '    as: Dr. Chen, Alice'],
                 Lines.entry_lines({ entities: [ALICE], mentioned_as: ['Dr. Chen', 'Alice'] })
    assert_empty Lines.entry_lines({ entities: [] })
  end

  def test_forget_question_says_how_to_undo
    assert_equal 'Soft delete 2 nodes mentioning Alice Chen (person)? `htm restore ID` brings each one back.',
                 Lines.forget_question(ALICE, 2)
  end
end

# `htm entities ...` and the entity options of the memory commands, against the test database
class EntitiesConsoleTest < Minitest::Test
  include EntityTestSupport

  Commands = HTM::Admin::MemoryCommands

  def setup
    super
    return unless @marker

    @htm = HTM.new(robot_name: 'EntitiesConsoleTest')
    @alice = entity('Alice Chen')
    @globex = entity('Globex', type: 'organization')
    @planet = entity('Mercury', type: 'location')
    @product = entity('Mercury', type: 'product')
    @first = node('Alice joined Globex', occurred_at: Time.new(2026, 1, 5))
    @second = node('Globex shipped Mercury', occurred_at: Time.new(2026, 2, 10))
    [[@first, @alice], [@first, @globex], [@second, @globex], [@second, @product]].each { |memory, named| mention(memory, named) }
  end

  # list

  def test_list_prints_a_table_of_one_type
    text, result = run_console(:Entities, type: 'organization') { it.list(limit: 500) }

    assert_includes result[:entities].map { it[:id] }, @globex.id
    assert(result[:entities].all? { it[:type] == 'organization' })
    assert_match(/^\s+#{@globex.id}\s+2\s+organization\s+.*#{named('Globex')}$/, text)
  end

  def test_list_json
    json = run_json(:Entities, type: 'person') { it.list(limit: 500) }

    assert_equal 'person', json['type']
    assert_includes json['entities'].map { it['name'] }, named('Alice Chen')
    assert_equal json['count'], json['entities'].size
  end

  def test_list_unmentioned_shows_the_entities_nothing_mentions
    text, result = run_console(:Entities, type: 'location') { it.list(limit: 100_000, unmentioned: true) }

    assert_includes result[:entities].map { it[:id] }, @planet.id
    assert result[:unmentioned]
    assert_match(/^\s+#{@planet.id}\s+0\s+location\s+-\s+#{named('Mercury')}$/, text)
    refute_includes run_json(:Entities, type: 'product') { it.list(limit: 100_000, unmentioned: true) }['entities'].map { it['id'] },
                    @product.id
    refute run_json(:Entities, type: 'location') { it.list(limit: 5) }['unmentioned']
  end

  # delete

  def test_delete_removes_an_entity_nothing_mentions
    text, result = run_console(:Entities, type: 'location') { it.delete(named('Mercury')) }

    assert_equal({ entity: { id: @planet.id, name: named('Mercury'), type: 'location' }, deleted: true }, result)
    assert_equal "Deleted #{named('Mercury')} (location, ##{@planet.id}); no memory mentioned it\n", text
    assert_equal @product.id, run_json(:Entities) { it.show(named('Mercury')) }['id']
  end

  def test_delete_json_and_refusal
    lonely = entity('Lonely')

    assert_equal({ 'entity' => { 'id' => lonely.id, 'name' => lonely.name, 'type' => 'person' }, 'deleted' => true },
                 run_json(:Entities) { it.delete(lonely.id.to_s) })
    error = assert_raises(HTM::EntityError) { console(:Entities).delete(named('Globex')) }
    assert_match(/is mentioned by 2 active nodes/, error.message)
  end

  # an unknown type

  def test_an_unknown_type_is_an_error_listing_the_known_types
    unknown = /\AError: unknown entity type "bogus"; the known types are person, organization, /
    entities = console(:Entities, type: 'bogus')
    attempts = {
      list: -> { entities.list }, show: -> { entities.show(named('Mercury')) }, nodes: -> { entities.nodes(named('Mercury')) },
      related: -> { entities.related(named('Mercury')) }, report: -> { entities.about(named('Mercury')) },
      remove: -> { entities.remove(@first.id, named('Mercury')) }, merge: -> { entities.merge(named('Mercury'), named('Globex')) },
      alias: -> { entities.alias_entity(named('Mercury'), 'M') }, delete: -> { entities.delete(named('Mercury')) },
      recall: -> { console(:Search).recall(@marker, strategy: 'fulltext', entity_type: 'person,bogus') },
      timeline: -> { console(:Search).entity_timeline(named('Mercury'), type: 'bogus') },
      forget: -> { console(:Edit, assume_yes: true).forget_entity(named('Mercury'), type: 'bogus') }
    }

    attempts.each { |command, attempt| assert_match(unknown, assert_raises(HTM::Admin::Error, command.to_s, &attempt).message, command.to_s) }
    assert_equal 2, HTM::Models::Entity.with_ids([@planet.id, @product.id]).count
  end

  def test_a_type_only_stored_entities_have_is_known_to_the_readers
    custom = entity('Voyager', type: "kind#{@marker.downcase}")

    assert_equal custom.id, console(:Entities, type: custom.entity_type).show(custom.name)[:id]
    assert_empty console(:Entities, type: custom.entity_type).list[:entities]
  end

  # show

  def test_show_prints_the_entity_and_what_it_is_mentioned_with
    text, = run_console(:Entities) { it.show(named('Globex')) }

    assert_includes text, "#{named('Globex')} (organization, ##{@globex.id})"
    assert_includes text, 'Mentioned in  2 memories'
    assert_includes text, 'Mentioned with:'
    assert_includes text, "1  #{named('Alice Chen')} (person)"
  end

  def test_show_json_by_id
    json = run_json(:Entities) { it.show(@alice.id.to_s) }

    assert_equal [named('Alice Chen'), 'person', 1], json.values_at('name', 'type', 'mention_count')
    assert_equal([named('Globex')], json['related'].map { it['name'] })
  end

  def test_show_tells_how_to_pick_one_of_several_types
    error = assert_raises(HTM::Admin::Error) { console(:Entities).show(named('Mercury')) }

    assert_match(/names 2 entities .*, or pass --type TYPE\z/, error.message)
    assert_equal @product.id, console(:Entities, type: 'product').show(named('Mercury'))[:id]
  end

  def test_show_raises_not_found_for_an_unknown_entity
    assert_match(/Entity not found/, assert_raises(HTM::NotFoundError) { console(:Entities).show(named('Nobody')) }.message)
  end

  # nodes

  def test_nodes_lists_the_memories_mentioning_the_entity
    text, result = run_console(:Entities) { it.nodes(named('Globex')) }

    assert_equal [@first.id, @second.id].sort, result[:nodes].map { it[:id] }.sort
    assert_includes text, "2 memories mentioning #{named('Globex')} (organization)"
    assert_equal [@alice.id, @globex.id].sort, result[:nodes].find { it[:id] == @first.id }[:entities].map { it[:id] }.sort
    assert_equal [nil, nil], result.values_at(:as_of, :timeframe)
    assert_includes text, "[#{@first.id}]"
    assert_includes text, "entities: #{named('Alice Chen')} (person), #{named('Globex')} (organization)"
  end

  def test_nodes_takes_a_timeframe_and_a_limit
    json = run_json(:Entities) { it.nodes(named('Globex'), timeframe: '2026-02-01..2026-02-28', limit: 5) }

    assert_equal([@second.id], json['nodes'].map { it['id'] })
    assert_equal '2026-02-01..2026-02-28', json['timeframe']
    assert_equal 1, console(:Entities).nodes(named('Globex'), limit: 1)[:count]
  end

  def test_nodes_as_of_keeps_the_memories_valid_then
    @second.update(valid_from: Time.new(2026, 2, 10))

    assert_equal([@first.id], console(:Entities).nodes(named('Globex'), as_of: '2026-01-20')[:nodes].map { it[:id] })
  end

  # related

  def test_related
    text, result = run_console(:Entities) { it.related(named('Globex'), limit: 1) }

    assert_equal 1, result[:count]
    assert_includes text, "Mentioned with #{named('Globex')} (organization), by memories shared:"
    assert_equal 2, run_json(:Entities) { it.related(named('Globex')) }['related'].size
  end

  # add / remove

  def test_add_then_remove_a_mention
    text, result = run_console(:Entities, type: 'organization') { it.add(@first.id, named('Initech')) }

    assert_equal [named('Initech'), 'organization'], result[:entity].values_at(:name, :type)
    assert_equal "Node #{@first.id} mentions #{named('Initech')} (organization, ##{result[:entity][:id]})\n", text

    assert_equal "Node #{@first.id} no longer mentions #{named('Initech')} (organization)\n",
                 run_console(:Entities) { it.remove(@first.id, named('Initech')) }.first
    assert_equal "Node #{@first.id} does not mention #{named('Initech')} (organization)\n",
                 run_console(:Entities) { it.remove(@first.id, named('Initech')) }.first
  end

  def test_add_and_remove_json
    added = run_json(:Entities, type: 'person') { it.add(@second.id, named('Alice Chen')) }

    assert_equal [@second.id, @alice.id], [added['node_id'], added['entity']['id']]
    assert_equal 1, run_json(:Entities) { it.remove(@second.id, named('Alice Chen')) }['removed']
  end

  def test_add_rejects_an_unknown_type
    error = assert_raises(HTM::Admin::Error) { console(:Entities, type: 'spaceship').add(@first.id, named('Enterprise')) }

    assert_match(/\AError: unknown entity type "spaceship"; the configured types are person, /, error.message)
  end

  # merge / unmerge / alias

  def test_merge_then_unmerge
    globix = entity('Globix', type: 'organization')
    mention(node('Globix hired'), globix)

    text, result = run_console(:Entities) { it.merge(named('Globix'), named('Globex')) }

    assert_equal({ merged: { id: globix.id, name: named('Globix'), type: 'organization' },
                   into: { id: @globex.id, name: named('Globex'), type: 'organization' } }, result)
    assert_includes text, "Merged #{named('Globix')} (organization, ##{globix.id}) into #{named('Globex')} (organization, ##{@globex.id})"
    assert_includes text, "now in 3 memories; undo with: htm entities unmerge #{globix.id}"

    assert_equal "#{named('Globix')} (organization, ##{globix.id}) stands for itself again, in 1 memory\n",
                 run_console(:Entities) { it.unmerge(globix.id.to_s) }.first
  end

  def test_merge_and_unmerge_json
    globix = entity('Globix', type: 'organization')

    merged = run_json(:Entities) { it.merge(globix.id.to_s, @globex.id.to_s) }

    assert_equal([globix.id, @globex.id], merged.values_at('merged', 'into').map { it['id'] })
    assert_equal [%w[id name type]] * 2, merged.values_at('merged', 'into').map(&:keys)
    assert_equal named('Globix'), run_json(:Entities) { it.unmerge(named('Globix')) }['name']
  end

  def test_alias
    text, result = run_console(:Entities) { it.alias_entity(named('Alice Chen'), named('Dr. Chen')) }

    assert_equal [named('Dr. Chen')], result[:aliases]
    assert_equal "#{named('Alice Chen')} (person, ##{@alice.id}) is also known as: #{named('Dr. Chen')}\n", text
    assert_equal @alice.id, run_json(:Entities) { it.show(named('Dr. Chen')) }['id']
  end

  # report

  def test_report_prints_everything_memory_holds
    text, result = run_console(:Entities) { it.about(named('Globex')) }

    assert_equal({ nodes: 2, deleted_nodes: 0, mentions: 2 }, result[:counts])
    assert_includes text, "What memory holds about #{named('Globex')} (organization, ##{@globex.id})"
    assert_includes text, 'Memories    2 active'
    assert_includes text, 'Memories, oldest first:'
    assert_operator text.index("[#{@first.id}]"), :<, text.index("[#{@second.id}]")
    assert_includes text, "as: #{named('Globex')}"
  end

  def test_report_json
    json = run_json(:Entities) { it.about(named('Alice Chen')) }

    assert_equal @alice.id, json['entity']['id']
    assert_equal([@first.id], json['nodes'].map { it['id'] })
  end

  # htm forget --entity

  def test_forget_entity_asks_and_cancels
    out = StringIO.new

    assert_nil console(:Edit, out:, input: StringIO.new("no\n")).forget_entity(named('Globex'))
    assert_includes out.string, "Soft delete 2 nodes mentioning #{named('Globex')} (organization)? `htm restore ID` brings each one back."
    assert_includes out.string, 'Cancelled'
    assert_equal 2, @globex.reload.mention_count
  end

  def test_forget_entity_soft_deletes_after_a_yes
    out = StringIO.new

    result = console(:Edit, out:, input: StringIO.new("yes\n")).forget_entity(named('Globex'))

    assert_equal [@first.id, @second.id].sort, result[:node_ids].sort
    assert_equal false, result[:permanent]
    assert_match(/Forgot 2 nodes mentioning #{named('Globex')} \(organization\): .*restore with: htm restore ID/, out.string)
    assert_predicate HTM::Models::Node.with_deleted.first(id: @first.id), :deleted?
  end

  def test_forget_entity_with_yes_and_json_prints_only_json
    out = StringIO.new

    console(:Edit, out:, json: true, assume_yes: true).forget_entity(named('Mercury'), type: 'product')

    assert_equal({ 'entity' => { 'id' => @product.id, 'name' => named('Mercury'), 'type' => 'product' },
                   'node_ids' => [@second.id], 'permanent' => false }, JSON.parse(out.string))
  end

  def test_forget_entity_without_memories_asks_nothing
    out = StringIO.new

    console(:Edit, out:, input: StringIO.new('')).forget_entity(named('Mercury'), type: 'location')

    assert_equal "Forgot 0 nodes mentioning #{named('Mercury')} (location).\n", out.string
  end

  def test_forget_entity_names_its_own_type_option
    error = assert_raises(HTM::Admin::Error) { console(:Edit).forget_entity(named('Mercury')) }

    assert_match(/or pass --entity-type TYPE\z/, error.message)
  end

  # htm timeline --entity

  def test_entity_timeline
    text, result = run_console(:Search) { it.entity_timeline(named('Globex')) }

    assert_equal({ id: @globex.id, name: named('Globex'), type: 'organization' }, result[:entity])
    assert_equal [@first.id, @second.id], result[:histories].flat_map { it[:node_ids] }.sort
    assert_operator text.index("[#{@first.id}]"), :<, text.index("[#{@second.id}]")
  end

  def test_entity_timeline_json_and_type
    json = run_json(:Search) { it.entity_timeline(named('Mercury'), type: 'product') }

    assert_equal @product.id, json['entity']['id']
    assert_equal 1, json['count']
    assert_match(/or pass --entity-type TYPE\z/, assert_raises(HTM::Admin::Error) { console(:Search).entity_timeline(named('Mercury')) }.message)
  end

  def test_entity_timeline_without_memories
    assert_equal "No active memory mentions #{named('Mercury')} (location)\n",
                 run_console(:Search) { it.entity_timeline(named('Mercury'), type: 'location') }.first
  end

  # htm remember --entities, htm show, htm recall --entity, htm stats

  def test_remember_links_the_named_entities
    out = StringIO.new

    result = console(:Edit, out:).remember("Alice visited the office #{@marker}", entities: [{ name: named('Alice Chen'), type: 'person' }])

    assert_includes HTM::Models::Node[result[:node_id]].entities.map(&:id), @alice.id
    assert_includes out.string, "entities: #{named('Alice Chen')} (person)"
  end

  def test_show_lists_the_entities_of_a_node
    text, = run_console(:Search) { it.show(@first.id) }

    assert_match(/Entities\s+#{named('Alice Chen')} \(person\), #{named('Globex')} \(organization\)/, text)
  end

  def test_recall_takes_entity_filters
    found = console(:Search).recall(@marker, strategy: 'fulltext', entities: [named('Alice Chen'), named('Globex')], entity_match: 'all')
    typed = console(:Search).recall(@marker, strategy: 'fulltext', entity_type: 'product')

    assert_equal([@first.id], found[:results].map { it[:id] })
    assert_equal([@second.id], typed[:results].map { it[:id] })
  end

  def test_stats_count_entities
    text, result = run_console(:Search, &:stats)

    assert_equal %i[total merged aliases mentions by_type], result[:entities].keys
    assert_operator result[:entities][:total], :>=, 4
    assert_match(/^Entities\n  total +\d+\n  merged +\d+\n  aliases +\d+\n  mentions +\d+\n  by type +.*person \d+/, text)
    assert_kind_of Hash, run_json(:Search, &:stats)['entities']['by_type']
  end

  private

  def console(name, out: StringIO.new, **) = Commands.const_get(name).new(memory: @htm, out:, **)

  # @return [Array] what the command printed and what it returned
  def run_console(name, **)
    out = StringIO.new
    result = yield console(name, out:, **)
    [out.string, result]
  end

  # @return [Hash] the JSON the command printed, which must be all it printed
  def run_json(name, **, &) = JSON.parse(run_console(name, json: true, **, &).first)
end
