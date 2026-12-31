# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::EntityScope and the entity options of HTM::SearchFilters
class EntityScopeTest < Minitest::Test
  include EntityTestSupport

  def test_no_entity_options_filter_nothing
    scope = HTM::EntityScope.build

    assert_same HTM::EntityScope::NONE, scope
    assert_predicate scope, :none?
    assert_empty scope.conditions('nodes.id')
    assert_equal ["namespace = 'default'"], HTM::SearchFilters.none.conditions
  end

  def test_match_and_types_are_validated
    assert_equal :all, HTM::EntityScope.match!('ALL')
    assert_equal :any, HTM::EntityScope.match!(nil)
    assert_raises(HTM::ValidationError) { HTM::EntityScope.match!(:most) }
    assert_equal %w[person work_of_art], HTM::EntityScope.types!([:Person, 'Work of Art', 'person'])
    assert_equal %w[person service], HTM::EntityScope.types!('person, service')
    assert_empty HTM::EntityScope.types!(nil)
    assert_raises(HTM::ValidationError) { HTM::EntityScope.types!("per'son") }
    assert_raises(HTM::ValidationError) { HTM::SearchFilters.build(entity_match: :most) }
  end

  def test_any_unites_the_families_and_all_keeps_them_apart
    alice = entity('Alice Chen')
    duplicate = entity('A. Chen')
    globex = entity('Globex', type: 'organization')
    duplicate.merge_into!(alice)
    family = [alice.id, duplicate.id].sort

    assert_equal [family], HTM::EntityScope.build(entity: alice.name).groups
    assert_equal [(family + [globex.id]).sort], HTM::EntityScope.build(entities: [duplicate.name, globex]).groups
    assert_equal [family, [globex.id]], HTM::EntityScope.build(entity: alice.id, entities: [globex.name], entity_match: :all).groups
  end

  def test_an_unknown_entity_matches_nothing
    alice = entity('Alice Chen')

    assert_equal ['FALSE'], HTM::EntityScope.build(entity: named('Nobody')).conditions('nodes.id')
    assert_equal [[alice.id]], HTM::EntityScope.build(entities: [named('Nobody'), alice.name]).groups
    assert_includes HTM::EntityScope.build(entities: [named('Nobody'), alice.name], entity_match: :all).conditions('nodes.id'), 'FALSE'
  end

  def test_a_shared_name_covers_every_entity_unless_the_type_narrows_it
    planet  = entity('Mercury', type: 'location')
    element = entity('Mercury', type: 'product')

    assert_equal [[planet.id, element.id].sort], HTM::EntityScope.build(entity: planet.name).groups
    assert_equal [[element.id]], HTM::EntityScope.build(entity: planet.name, entity_type: :product).groups
  end

  def test_conditions_name_the_node_id_column_and_the_types
    alice = entity('Alice Chen')
    conditions = HTM::EntityScope.build(entity: alice, entity_type: %i[person service]).conditions('n.id')

    assert_equal 2, conditions.size
    assert_includes conditions.first, "fne.node_id = n.id AND fne.entity_id IN (#{alice.id})"
    assert_includes conditions.last, "entity_type IN ('person', 'service')"
    conditions.each { refute_includes it, '?' }
  end

  def test_search_filters_carry_the_scope_in_conditions_and_cache_key
    alice = entity('Alice Chen')
    plain = HTM::SearchFilters.none
    about = HTM::SearchFilters.build(entity: alice.name)
    typed = HTM::SearchFilters.build(entity_type: :person)

    assert_equal [[alice.id]], about.entity_scope.groups
    assert_equal 1, about.conditions(table_alias: 'n').grep(/fne\.node_id = n\.id/).size
    assert_equal 3, [plain, about, typed].map(&:cache_key).uniq.size
    assert_equal about.cache_key, HTM::SearchFilters.build(entity: alice.id).cache_key
  end

  def test_apply_narrows_a_node_dataset
    alice = entity('Alice Chen')
    about = node('Alice Chen was here')
    other = node('somebody else was here')
    mention(about, alice)
    mine = HTM::Models::Node.where(id: [about.id, other.id])

    assert_equal [about.id], HTM::SearchFilters.build(entity: alice).apply(mine).select_map(:id)
    assert_equal [about.id, other.id].sort, HTM::SearchFilters.none.apply(mine).select_map(:id).sort
  end
end
