# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'minitest/mock'

# HTM::Robots::Teams::EntityCurator: candidate pairs, obvious merges, robot cases, review stamps
class RobotsEntityCuratorTest < Minitest::Test
  include EntityTestSupport

  CURATOR = HTM::Robots::Teams::EntityCurator

  # Records the briefs a team would send to a robot
  class FakeRobot
    attr_reader :briefs

    def initialize = @briefs = []

    def run(brief, **)
      @briefs << brief
    end
  end

  def setup
    super
    @robot = FakeRobot.new
  end

  # candidate pairs

  def test_pending_pairs_similar_entities_of_one_type
    alice = entity('Alice Chen')
    alike = entity('Alice Chenn')
    entity('Bob Ruiz')
    entity('Alice Chen', type: 'organization')

    pairs = pending

    assert_equal([[alice.id, alike.id]], pairs.map { it.values_at(:a, :b) })
    assert_equal ['person', alice.name, alike.name], pairs.first.values_at(:type, :a_name, :b_name)
    assert_operator pairs.first[:similarity], :>=, 0.7
  end

  def test_pending_matches_aliases_too
    alice = entity('Alice Chen')
    globex = entity('Globex Holdings')
    globex.add_alias(named('Alice Chenn'))

    assert_equal([[alice.id, globex.id]], pending.map { it.values_at(:a, :b) })
  end

  def test_pending_leaves_out_merged_deleted_and_reviewed_entities
    alice = entity('Alice Chen')
    merged = entity('Alice Chenn')
    deleted = entity('Alice Chenm')
    reviewed = entity('Alice Chenq')
    merged.merge_into!(alice)
    deleted.soft_delete!
    HTM::Robots::Actions::EntityPair.of([alice.id, reviewed.id]).stamp

    assert_empty pending
    assert_equal([[alice.id, reviewed.id]], pending(team: curator('someone_else')).map { it.values_at(:a, :b) })
  end

  def test_pending_honours_the_limit_and_min_similarity
    entity('Alice Chen')
    entity('Alice Chenn')
    entity('Alice Chennn')

    assert_equal 3, pending.size
    assert_equal 1, curator.pending(1).size
    assert_empty pending(team: curator(min_similarity: 0.99))
  end

  # Pairs the default min_similarity (0.6) misses or barely reaches: [first, second, type, pg_trgm similarity]
  CONTAINED_PAIRS = [
    ['Acme', 'Acme Inc', 'organization', 0.56],
    ['Acme Inc', 'Acme Incorporated', 'organization', 0.42],
    ['Globex', 'Globex Inc', 'organization', 0.64],
    ['A. Chen', 'Alice Chen', 'person', 0.50],
    ['Dr. Chen', 'Alice Chen', 'person', 0.36],
    ['Dr. Alice Chen', 'Alice Chen', 'person', 0.79],
    ['IBM', 'IBM Corporation', 'organization', 0.25],
    ['N. Carolina', 'North Carolina', 'place', 0.63]
  ].freeze

  # Different things that share a word: [first, second, type]
  UNRELATED_PAIRS = [
    ['Alice Chen', 'Bob Chen', 'person'],
    ['Alice Chen', 'Alice Cooper', 'person'],
    ['Bank of America', 'Bank of England', 'organization'],
    ['New York', 'New Zealand', 'place'],
    ['United States', 'United Kingdom', 'place'],
    ['Dr. Chen', 'Dr. Smith', 'person'],
    ['Acme Inc', 'Apex Inc', 'organization'],
    ['Dr. Pepper', 'Pepper Snapple', 'product']
  ].freeze

  def test_pending_finds_names_contained_in_one_another
    CONTAINED_PAIRS.each do |first, second, type, similarity|
      pair = pair_of(first, second, type:)

      assert pair, "#{first} / #{second}"
      assert pair[:contained], "#{first} / #{second}"
      assert_in_delta similarity, pair[:similarity], 0.01, "#{first} / #{second}"
    end
  end

  def test_pending_leaves_out_names_that_only_share_a_word
    UNRELATED_PAIRS.each do |first, second, type|
      assert_nil pair_of(first, second, type:), "#{first} / #{second}"
      refute HTM::Robots::EntityNames.contained?(first, second, type:), "#{first} / #{second}"
    end
  end

  def test_pending_agrees_with_entity_names_on_containment
    CONTAINED_PAIRS.each do |first, second, type, _similarity|
      assert HTM::Robots::EntityNames.contained?(first, second, type:), "#{first} / #{second}"
    end
  end

  def test_pending_ignores_titles_and_legal_forms_for_their_own_type_only
    assert pair_of('Dr. Chen', 'Alice Chen', type: 'person')
    assert_nil pair_of('Dr. Chen', 'Alice Chen', type: 'product')
    assert pair_of('Acme Inc', 'Acme Incorporated', type: 'organization')[:contained]
    refute pair_of('Acme Inc', 'Acme Incorporated', type: 'place')
  end

  def test_pending_matches_contained_aliases_and_lists_contained_pairs_first
    alice = entity('Alice Chen')
    alike = entity('Alice Chenn')
    ruiz = entity('Roberto Ruiz')
    ruiz.add_alias(named('Dr. Chen'))

    pairs = pending

    assert_equal([[alice.id, ruiz.id], [alice.id, alike.id]], pairs.map { it.values_at(:a, :b) })
    assert_equal([true, false], pairs.map { it[:contained] })
  end

  def test_pending_finds_contained_names_whatever_min_similarity_is
    entity('Dr. Chen')
    entity('Alice Chen')

    assert_equal 1, pending(team: curator(min_similarity: 0.99)).size
  end

  def test_the_team_does_nothing_when_there_are_no_entities
    team = curator
    HTM.db.transaction(rollback: :always) do
      HTM.db[:entities].delete

      assert_empty team.pending(5)
      assert_equal 0, team.work_once(limit: 5)
      assert_equal 0, team.pending_count
    end

    assert_empty @robot.briefs
  end

  # obvious cases

  def test_obvious_rule_reads_the_pair
    assert_equal :honorific, CURATOR.obvious_rule(a_name: 'Dr. Alice Chen', b_name: 'Alice Chen', type: 'person')
    assert_nil CURATOR.obvious_rule(a_name: 'Alice Chen', b_name: 'Alice Chenn', type: 'person')
  end

  def test_an_obvious_pair_is_merged_without_a_robot_into_the_more_mentioned_entity
    titled = entity('Dr. Alice Chen')
    plain = entity('Alice Chen')
    mention(node('Alice Chen spoke'), plain)
    team = curator

    handled = work(team)

    assert_equal 1, handled
    assert_empty @robot.briefs
    assert_equal plain.id, titled.refresh.merged_into_id
    assert_equal %i[merge_entities honorific], [team.decisions.last[:decision], team.decisions.last.dig(:result, :rule)]
    assert HTM::Robots::Actions::EntityPair.of([titled.id, plain.id]).reviewed?
  end

  def test_an_obvious_merge_keeps_the_older_entity_on_a_tie
    first  = HTM::Models::Entity.create(name: "#{@marker} Acme Corp", entity_type: 'organization')
    second = HTM::Models::Entity.create(name: "#{@marker} Acme", entity_type: 'organization')

    work(curator)

    assert_equal first.id, second.refresh.merged_into_id
    assert_equal [first, second], CURATOR.keep_first([second, first])
  end

  def test_an_undone_obvious_merge_is_not_made_again
    titled = entity('Dr. Alice Chen')
    plain = entity('Alice Chen')
    work(curator)
    merged = [titled, plain].map(&:refresh).find(&:merged?)

    merged.unmerge!
    handled = work(curator)

    assert_equal 0, handled
    refute merged.refresh.merged?
  end

  def test_contained_names_a_rule_covers_are_merged_without_a_robot
    acme = HTM::Models::Entity.create(name: "#{@marker} Acme", entity_type: 'organization')
    inc = HTM::Models::Entity.create(name: "#{@marker} Acme Inc", entity_type: 'organization')
    full = HTM::Models::Entity.create(name: "#{@marker} Acme Incorporated", entity_type: 'organization')
    team = curator(min_similarity: 0.99)

    assert_equal 3, work(team)
    assert_empty @robot.briefs
    assert_equal([acme.id, acme.id], [inc, full].map { it.refresh.canonical.id })
    assert_equal [:legal_suffix], team.decisions.map { it.dig(:result, :rule) }.uniq
  end

  def test_two_legal_forms_do_not_meet_in_the_bare_name
    HTM.db.transaction(rollback: :always) do
      acme, inc, ltd = ['Acme', 'Acme Inc', 'Acme Ltd'].map { HTM::Models::Entity.create(name: "#{@marker} #{it}", entity_type: 'organization') }
      team = curator(min_similarity: 0.99)

      3.times { work(team) }

      assert_equal 1, [inc, ltd].count { it.refresh.merged_into_id == acme.id }, 'only one legal form is merged unseen'
      refute_equal inc.canonical.id, ltd.canonical.id
      assert_operator @robot.briefs.size, :>=, 1
    end
  end

  def test_an_alias_of_another_legal_form_sends_the_pair_to_a_robot
    acme = HTM::Models::Entity.create(name: "#{@marker} Acme", entity_type: 'organization')
    inc = HTM::Models::Entity.create(name: "#{@marker} Acme Inc", entity_type: 'organization')
    acme.add_alias("#{@marker} Acme GmbH")
    team = curator(min_similarity: 0.99)

    work(team)

    assert_equal 1, @robot.briefs.size
    refute_predicate inc.refresh, :merged?
    assert team.needs_robot?(a: acme.id, b: inc.id, a_name: acme.name, b_name: inc.name, type: 'organization')
  end

  def test_names_differing_in_a_symbol_go_to_a_robot
    HTM.db.transaction(rollback: :always) do
      languages = ['C', 'C++', 'C#'].map { HTM::Models::Entity.create(name: it, entity_type: 'product') }
      ids = languages.map(&:id)
      team = curator(min_similarity: 0.99)
      pairs = team.pending(100_000).select { (it.values_at(:a, :b) - ids).empty? }

      team.stub(:pending, pairs) { team.work_once(limit: 10) }

      assert_equal pairs.size, @robot.briefs.size
      assert_equal([false] * 3, languages.map { it.refresh.merged? })
    end
  end

  # robot cases

  def test_contained_names_no_rule_covers_go_to_a_robot
    alice = entity('Alice Chen')
    others = [entity('A. Chen'), entity('Dr. Chen')]
    team = curator(min_similarity: 0.99)

    work(team)

    assert_equal 3, @robot.briefs.size
    assert_match(/one name is contained in the other/, @robot.briefs.first)
    assert_equal([false] * 3, [alice, *others].map { it.refresh.merged? })
  end

  def test_a_title_and_a_bare_surname_are_candidates
    [['Mr. Chen', 'Mrs. Chen'], ['Dr. Chen', 'Mr. Chen'], ['Dr. Chen', 'Chen']].each do |first, second|
      pair = pair_of(first, second, type: 'person')

      assert pair && pair[:contained], "#{first} / #{second}"
      assert_nil CURATOR.obvious_rule(pair), "#{first} / #{second}"
    end
  end

  def test_a_title_and_a_bare_surname_go_to_a_robot
    HTM.db.transaction(rollback: :always) do
      people = ['Mr. Chen', 'Mrs. Chen', 'Dr. Chen', 'Chen'].map { HTM::Models::Entity.create(name: it, entity_type: 'person') }
      ids = people.map(&:id)
      team = curator(min_similarity: 0.99)
      pairs = team.pending(100_000).select { (it.values_at(:a, :b) - ids).empty? }

      team.stub(:pending, pairs) { team.work_once(limit: 10) }

      assert_equal 6, @robot.briefs.size
      assert_equal([false] * 4, people.map { it.refresh.merged? })
    end
  end

  def test_likeness_says_when_one_name_is_contained_in_the_other
    assert_equal 'name similarity 0.36; one name is contained in the other',
                 CURATOR.likeness(similarity: 0.3636, contained: true)
    assert_equal 'name similarity 0.82', CURATOR.likeness(similarity: 0.8234, contained: false)
  end

  def test_an_unclear_pair_goes_to_a_robot_once
    entity('Alice Chen')
    alike = entity('Alice Chenn')
    team = curator

    assert_equal [1, 0], [work(team), work(team)]
    assert_equal 1, @robot.briefs.size
    refute_predicate alike.refresh, :merged?
  end

  def test_the_brief_shows_both_entities
    alice = entity('Alice Chen')
    alike = entity('Alice Chenn')

    brief = curator.brief(a: alice.id, b: alike.id, type: 'person', similarity: 0.8234)

    assert_equal <<~TEXT, brief
      Are these two person records the same real-world person? (name similarity 0.82)

      <material>
      - id #{alice.id}: #{alice.name} (person; in 0 memories) e.g.#{' '}
      - id #{alike.id}: #{alike.name} (person; in 0 memories) e.g.#{' '}
      </material>
    TEXT
  end

  def test_the_brief_survives_a_vanished_entity
    assert_match(/- id 0: \(no longer there\)/, curator.brief(a: 0, b: 0, type: 'person', similarity: 0.7))
  end

  def test_the_team_offers_the_entity_tools
    assert_equal(%w[MergeEntities AliasEntity KeepEntitiesSeparate], curator.tool_classes.map { it.name.split('::').last })
    assert_equal 'entity_curator', curator.slug
  end

  private

  def curator(slug = nil, min_similarity: 0.7)
    settings = HTM::Robots.settings.merge(entity_curator: { min_similarity: })
    team = CURATOR.new(settings:, robot_factory: ->(_) { @robot })
    team.define_singleton_method(:slug) { slug } if slug
    team
  end

  # The team's pending pairs among this test's entities
  def pending(team: curator)
    team.pending(1000).select { it[:a_name].include?(@marker) && it[:b_name].include?(@marker) }
  end

  # The pending pair of two entities with exactly these names, nil when
  # they are not a candidate pair. Nothing is left behind.
  def pair_of(first, second, type:)
    HTM.db.transaction(rollback: :always) do
      ids = [first, second].map { HTM::Models::Entity.create(name: it, entity_type: type).id }
      curator(min_similarity: 0.6).pending(100_000).find { it.values_at(:a, :b) == ids }
    end
  end

  # Handles this test's pending pairs; returns how many there were
  def work(team)
    pairs = pending(team:)
    team.stub(:pending, pairs) { team.work_once(limit: 10) }
  end
end
