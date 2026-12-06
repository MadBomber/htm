# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'minitest/mock'

# HTM's entity API (HTM::EntityMemory), remember(entities:), timeline(entity:)
# and first_mention's use of the entity index
class EntityMemoryTest < Minitest::Test
  include EntityTestSupport

  def setup
    super
    @htm = HTM.new(robot_name: "entity-memory-#{@marker}")
    @alice  = named('Alice Chen')
    @globex = named('Globex')
  end

  def teardown
    HTM::Models::Robot.where(name: "entity-memory-#{@marker}").delete if database_available? && @marker
    super
  end

  # remember(entities:)

  def test_remember_links_known_entities_without_extraction
    id = remember('Kickoff with Globex went well', entities: [{ name: @globex, type: :organization }, { 'name' => @alice, 'type' => 'person' }])

    assert_equal [@alice, @globex], HTM::Models::Node[id].entities.map(&:name)
    refute HTM.config.extract_entities
  end

  def test_remember_still_extracts_when_enabled
    HTM.configure do |config|
      config.entity.enabled = true
      config.entity_extractor = ->(_text, _existing) { [{ text: @alice, type: 'person', canonical_name: @alice }] }
    end
    HTM::EntityService.reset_circuit_breaker!

    id = remember("#{@alice} met Globex", entities: [{ name: @globex, type: :organization }])

    assert_equal [@alice, @globex], HTM::Models::Node[id].entities.map(&:name)
  end

  def test_remember_validates_entities_before_storing
    content = "Nothing is stored for a bad entity #{@marker}"

    assert_raises(HTM::ValidationError) { @htm.remember(content, entities: 'Globex') }
    assert_raises(HTM::ValidationError) { @htm.remember(content, entities: ['Globex']) }
    assert_raises(HTM::ValidationError) { @htm.remember(content, entities: [{ name: @globex }]) }
    assert_raises(HTM::EntityError) { @htm.remember(content, entities: [{ name: @globex, type: :spaceship }]) }
    assert_raises(HTM::EntityError) { @htm.remember(content, entities: [{ name: ' ', type: :person }]) }
    assert_equal 0, HTM::Models::Node.with_deleted.where(content:).count
  end

  def test_known_entities_reach_propositions_extracted_earlier
    fact = "#{@alice} lives in Berlin #{@marker}"
    HTM.configure do |config|
      config.proposition.enabled = true
      config.proposition_extractor = ->(_text) { [fact] }
    end
    remember("#{@alice} moved to Berlin last year")

    remember("#{@alice} moved to Berlin last year", entities: [{ name: @alice, type: :person }])

    assert_equal [@alice], HTM::Models::Node.first(content: fact).entities.map(&:name)
  end

  # Lookups

  def test_entities_lists_the_most_mentioned_with_their_other_names
    2.times { remember("#{@alice} note #{it}", entities: [person]) }
    remember('Globex note', entities: [organization])
    @htm.alias_entity(@alice, named('Dr. Chen'))

    mine = @htm.entities(limit: 500).select { it[:name].include?(@marker) }

    assert_equal([[@alice, 2], [@globex, 1]], mine.map { it.values_at(:name, :mention_count) })
    assert_equal [named('Dr. Chen')], mine.first[:aliases]
    assert_equal [@globex], @htm.entities(type: :organization, limit: 500).map { it[:name] }.grep(/#{@marker}/)
    assert_raises(HTM::ValidationError) { @htm.entities(limit: 0) }
  end

  def test_entity_describes_one_entity_under_any_name
    first = remember("#{@alice} joined", entities: [person], occurred_at: '2024-02-01')
    remember("#{@alice} left", entities: [person], occurred_at: '2025-02-01')
    @htm.alias_entity(@alice, named('Dr. Chen'))

    facts = @htm.entity(named('Dr. Chen'))

    assert_equal %i[id name type description aliases mention_count first_seen_at last_seen_at], facts.keys
    assert_equal [@alice, 'person', [named('Dr. Chen')], 2], facts.values_at(:name, :type, :aliases, :mention_count)
    assert_equal HTM::Models::Node[first].occurred_at, facts[:first_seen_at]
    assert_equal facts, @htm.entity(facts[:id])
    assert_raises(HTM::NotFoundError) { @htm.entity(named('Nobody')) }
  end

  def test_entity_needs_a_type_for_a_shared_name
    remember('Mercury is close to the sun', entities: [{ name: named('Mercury'), type: :location }])
    remember('Mercury is a liquid metal', entities: [{ name: named('Mercury'), type: :product }])

    assert_raises(HTM::EntityError) { @htm.entity(named('Mercury')) }
    assert_equal 'product', @htm.entity(named('Mercury'), type: :product)[:type]
  end

  def test_entity_nodes_are_latest_first_and_take_time_filters
    old = remember("#{@alice} lived in Paris", entities: [person], occurred_at: '2024-01-10', valid_until: '2024-12-01')
    new = remember("#{@alice} lives in Berlin", entities: [person], occurred_at: '2025-01-10')

    assert_equal [new, old], @htm.entity_nodes(@alice).map(&:id)
    assert_equal [new], @htm.entity_nodes(@alice, limit: 1).map(&:id)
    assert_equal [old], @htm.entity_nodes(@alice, as_of: '2024-06-01').map(&:id)
    assert_equal [new], @htm.entity_nodes(@alice, timeframe: Time.utc(2025, 1, 1)..Time.utc(2025, 2, 1)).map(&:id)
    assert_raises(HTM::ValidationError) { @htm.entity_nodes(@alice, timeframe: :auto) }
    assert_raises(HTM::ValidationError) { @htm.entity_nodes(@alice, limit: -1) }
  end

  def test_related_entities_weigh_shared_active_nodes
    both = [person, organization]
    shared = 2.times.map { remember("#{@alice} met Globex #{it}", entities: both) }
    remember("#{@alice} met Initech", entities: [person, { name: named('Initech'), type: :organization }])
    remember('Globex alone', entities: [organization])

    assert_equal([[@globex, 'organization', 2], [named('Initech'), 'organization', 1]],
                 @htm.related_entities(@alice).map { it.values_at(:name, :type, :weight) })
    assert_equal([@globex], @htm.related_entities(@alice, limit: 1).map { it[:name] })

    @htm.forget(shared.first)
    assert_equal([1, 1], @htm.related_entities(@alice).map { it[:weight] })
  end

  def test_related_entities_count_merged_entities_as_one
    remember("#{@alice} met Globex", entities: [person, organization])
    remember("#{@alice} met GBX", entities: [person, { name: named('GBX Inc'), type: :organization }])
    @htm.merge_entities(named('GBX Inc'), into: @globex)

    assert_equal([[@globex, 2]], @htm.related_entities(@alice).map { it.values_at(:name, :weight) })
    assert_equal([[@alice, 2]], @htm.related_entities(named('GBX Inc')).map { it.values_at(:name, :weight) })
  end

  # Corrections

  def test_add_and_remove_entity_on_a_node
    id = remember('A node about somebody')

    assert_equal({ name: @alice, type: 'person' }, @htm.add_entity(id, @alice, type: :person).slice(:name, :type))
    assert_equal [id], @htm.entity_nodes(@alice).map(&:id)
    assert_equal 1, @htm.remove_entity(id, @alice)
    assert_empty @htm.entity_nodes(@alice)
    assert_equal 0, @htm.remove_entity(id, @alice)
  end

  def test_add_entity_reports_what_is_wrong
    id = remember('Another node about somebody')

    assert_raises(HTM::ValidationError) { @htm.add_entity('x', @alice, type: :person) }
    assert_raises(HTM::NotFoundError) { @htm.add_entity(999_999_999, @alice, type: :person) }
    assert_raises(HTM::EntityError) { @htm.add_entity(id, @alice, type: :spaceship) }
    assert_raises(HTM::NotFoundError) { @htm.remove_entity(id, named('Nobody')) }
  end

  def test_merge_and_unmerge_entities
    one = remember("#{@alice} spoke", entities: [person])
    two = remember('A. Chen wrote', entities: [{ name: named('A. Chen'), type: :person }])

    merged = @htm.merge_entities(named('A. Chen'), into: @alice)

    assert_equal [@alice, 2, [named('A. Chen')]], merged.values_at(:name, :mention_count, :aliases)
    assert_equal [one, two].sort, @htm.entity_nodes(named('A. Chen')).map(&:id).sort
    assert_raises(HTM::EntityError) { @htm.merge_entities(named('A. Chen'), into: @alice) }

    assert_equal [named('A. Chen'), 1], @htm.unmerge_entity(named('A. Chen')).values_at(:name, :mention_count)
    assert_equal [one], @htm.entity_nodes(@alice).map(&:id)
    assert_raises(HTM::NotFoundError) { @htm.unmerge_entity(named('A. Chen')) }
  end

  def test_name_holder_is_another_entity_with_that_name
    remember("#{@alice} spoke", entities: [person])
    remember('Globex listened', entities: [organization])
    alice, globex = [@alice, @globex].map { HTM::Models::Entity.lookup(it) }

    assert_equal globex.id, HTM::EntityMemory::Facts.name_holder(alice, @globex).id
    assert_nil HTM::EntityMemory::Facts.name_holder(alice, @alice)
    assert_nil HTM::EntityMemory::Facts.name_holder(alice, named('Nobody'))
  end

  def test_alias_entity_records_a_name_once
    remember("#{@alice} spoke", entities: [person])
    remember('Globex listened', entities: [organization])

    assert_equal [named('Dr. Chen')], @htm.alias_entity(@alice, named('Dr. Chen'))[:aliases]
    assert_equal [named('Dr. Chen')], @htm.alias_entity(@alice, named('dr. chen'))[:aliases]
    assert_raises(HTM::ValidationError) { @htm.alias_entity(@alice, ' ') }
    assert_raises(HTM::EntityError) { @htm.alias_entity(@alice, @globex) }
    assert_raises(HTM::NotFoundError) { @htm.alias_entity(named('Nobody'), 'x') }
  end

  # Governance

  def test_forget_entity_soft_deletes_its_nodes_and_restore_brings_them_back
    hers  = 2.times.map { remember("#{@alice} said #{it}", entities: [person]) }
    other = remember('Globex said something', entities: [organization])
    @htm.alias_entity(@alice, named('Dr. Chen'))

    assert_raises(ArgumentError) { @htm.forget_entity(@alice) }
    assert_equal hers.sort, @htm.forget_entity(named('Dr. Chen'), confirm: :confirmed).sort

    assert_empty @htm.entity_nodes(@alice)
    assert_equal 0, @htm.entity(@alice)[:mention_count]
    assert_empty @htm.recall("said #{@marker}", entity: @alice)
    assert_empty @htm.timeline(entity: @alice)
    assert_equal [other], @htm.entity_nodes(@globex).map(&:id)

    hers.each { @htm.restore(it) }
    assert_equal hers.sort, @htm.entity_nodes(@alice).map(&:id).sort
  end

  def test_entity_report_says_what_memory_holds
    first = remember("#{@alice} joined Globex", entities: [person, organization], occurred_at: '2024-02-01')
    last  = remember("Dr. Chen left", entities: [{ name: @alice, type: :person, surface_text: 'Dr. Chen' }], occurred_at: '2025-02-01')
    gone  = remember("#{@alice} was mentioned once", entities: [person])
    @htm.forget(gone)

    report = @htm.entity_report(@alice)

    assert_equal %i[entity counts related nodes], report.keys
    assert_equal [@alice, 2], report[:entity].values_at(:name, :mention_count)
    assert_equal({ nodes: 2, deleted_nodes: 1, mentions: 2 }, report[:counts])
    assert_equal([[@globex, 1]], report[:related].map { it.values_at(:name, :weight) })
    assert_equal([first, last], report[:nodes].map { it[:id] })
    assert_equal([[@alice], ['Dr. Chen']], report[:nodes].map { it[:mentioned_as] })
    assert_equal %i[id content mentioned_as occurred_at occurred_until valid_from valid_until created_at epistemic_status confidence],
                 report[:nodes].first.keys
  end

  # timeline(entity:) and first_mention

  def test_timeline_of_an_entity_is_one_history_in_event_time_order
    paris  = remember("#{@alice} lives in Paris", entities: [person], valid_from: '2024-01-01')
    joined = remember("#{@alice} joined Globex", entities: [person], occurred_at: '2024-06-01')
    berlin = remember("#{@alice} lives in Berlin", entities: [person], valid_from: '2025-01-01', supersedes: paris, reason: 'moved')
    remember('Globex opened an office', entities: [organization], occurred_at: '2024-03-01')

    histories = @htm.timeline(entity: @alice)
    entries   = histories.first[:entries]

    assert_equal 1, histories.size
    assert_equal [paris, joined, berlin], histories.first[:node_ids]
    assert_equal(%w[superseded current current], entries.select { it[:type] == 'state' }.map { it[:status] })
    assert_equal([[berlin, paris, 'moved']], entries.select { it[:type] == 'transition' }.map { it.values_at(:node_id, :replaces, :reason) })
    assert_equal(entries.map { it[:at] }.sort, entries.map { it[:at] })
  end

  def test_timeline_takes_a_subject_or_an_entity
    remember("#{@alice} spoke", entities: [person])

    assert_raises(HTM::ValidationError) { @htm.timeline('spoke', entity: @alice) }
    assert_raises(HTM::ValidationError) { @htm.timeline }
    assert_raises(HTM::NotFoundError) { @htm.timeline(entity: named('Nobody')) }
    assert_equal 1, @htm.timeline(entity: @alice).first[:node_ids].size
  end

  def test_first_mention_of_an_entity_reads_the_entity_index
    @htm.alias_entity(@htm.add_entity(remember('She joined the board', occurred_at: '2023-05-01'), @alice, type: :person)[:id],
                      named('Dr. Chen'))
    remember("#{@alice} spoke at the summit", entities: [person], occurred_at: '2024-05-01')

    answer = @htm.first_mention(named('Dr. Chen'))

    assert_equal({ name: @alice, type: 'person' }, answer[:entity].slice(:name, :type))
    assert_equal [true, 2, Time.parse('2023-05-01')], answer.values_at(:established, :matches, :earliest_known)
    assert_match(/She joined the board/, answer[:earliest_direct][:content])
    assert_equal 1, @htm.first_mention(@alice, timeframe: Time.utc(2024, 1, 1)..Time.utc(2024, 12, 31))[:matches]
  end

  def test_first_mention_of_another_topic_still_searches
    remember("The summit was announced", occurred_at: '2024-05-01')

    answer = @htm.first_mention("summit announced #{@marker}")

    assert_nil answer[:entity]
    assert_equal 1, answer[:matches]
  end

  # entities(unmentioned:), delete_entity

  def test_entities_unmentioned_lists_the_entities_no_active_node_mentions
    kind      = "kind#{@marker.downcase}"
    lonely    = entity('Lonely', type: kind)
    parent    = entity('Parent', type: kind)
    forgotten = entity('Forgotten', type: kind)
    mention(node('the child is mentioned'), entity('Child', type: kind).tap { it.merge_into!(parent) })
    mention(node('a forgotten memory'), forgotten).then { HTM::Models::Node[it.node_id].soft_delete! }

    listed = @htm.entities(type: kind, unmentioned: true)

    assert_equal([forgotten.id, lonely.id], listed.map { it[:id] })
    assert_equal([[0, nil, nil]] * 2, listed.map { it.values_at(:mention_count, :first_seen_at, :last_seen_at) })
    assert_equal([parent.id], @htm.entities(type: kind).map { it[:id] })
    assert_equal([forgotten.id], @htm.entities(type: kind, unmentioned: true, limit: 1).map { it[:id] })
    assert_includes @htm.entities(unmentioned: true, limit: 100_000).map { it[:id] }, lonely.id
  end

  def test_delete_entity_soft_deletes_an_entity_nothing_mentions
    planet  = entity('Mercury', type: 'location')
    product = entity('Mercury', type: 'product')

    deleted = @htm.delete_entity(named('Mercury'), type: :product)

    assert_equal({ id: product.id, name: named('Mercury'), type: 'product', mention_count: 0 },
                 deleted.slice(:id, :name, :type, :mention_count))
    assert_predicate HTM::Models::Entity.with_deleted.first(id: product.id), :deleted?
    assert_equal planet.id, @htm.entity(named('Mercury'))[:id]
    assert_equal planet.id, @htm.delete_entity(planet.id)[:id]
    assert_raises(HTM::NotFoundError) { @htm.delete_entity(named('Mercury')) }
  end

  def test_delete_entity_refuses_an_entity_still_in_use
    id      = remember("#{@alice} wrote", entities: [person])
    parent  = entity('Parent Corp', type: 'organization')
    entity('Child Corp', type: 'organization').merge_into!(parent)

    mentioned = assert_raises(HTM::EntityError) { @htm.delete_entity(@alice) }
    standing  = assert_raises(HTM::EntityError) { @htm.delete_entity(parent.id) }

    assert_match(/is mentioned by 1 active node; forget its memories \(forget_entity\) or unlink it \(remove_entity\) first/, mentioned.message)
    assert_match(/stands for 1 merged entity \(#\d+\); unmerge it first/, standing.message)
    @htm.remove_entity(id, @alice)
    assert_equal @alice, @htm.delete_entity(@alice)[:name]
  end

  def test_delete_entity_clears_cached_searches
    entity('Lonely')
    @htm.long_term_memory.stub(:clear_cache!, -> { throw :cleared }) do
      assert_throws(:cleared) { @htm.delete_entity(named('Lonely')) }
    end
  end

  private

  def person = { name: @alice, type: :person }

  def organization = { name: @globex, type: :organization }

  def remember(text, **) = @htm.remember("#{text} #{@marker}", **)
end
