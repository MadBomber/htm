# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::Profile and its parts: the rules a write is held to, which sources
# still count, the order and status of entries, and the one write path
class ProfileTest < Minitest::Test
  include EntityTestSupport

  def setup
    super
    @maria = entity('Maria Okafor')
  end

  # settings

  def test_limits_default_to_forty_entries_of_two_hundred_characters
    config = HTM::Config.new

    assert_equal [40, 200], [config.profile_max_entries, config.profile_max_entry_length]
    assert_equal HTM::Profile::Limits.new(max_entries: 40, max_entry_length: 200), HTM::Profile::Limits.current(config)
  end

  def test_limits_must_be_positive
    %i[max_entries max_entry_length].each do |key|
      config = HTM::Config.new
      config.profile.send(:"#{key}=", 0)

      error = assert_raises(StandardError) { config.validate_settings! }

      assert_match(/profile.#{key} must be a positive whole number \(got 0\)/, error.message)
    end
  end

  # rules

  def test_kind_is_one_of_four
    assert_equal 'instruction', HTM::Profile::Rules.kind!(' Instruction ')
    assert_reason(:unknown_kind) { HTM::Profile::Rules.kind!(:mood) }
  end

  def test_content_is_one_line_within_the_limit
    limits = HTM::Profile::Limits.new(max_entries: 40, max_entry_length: 20)

    assert_equal 'Maria lives in Lagos', HTM::Profile::Rules.content!("  Maria lives\n\tin   Lagos ", limits)
    assert_reason(:blank_content) { HTM::Profile::Rules.content!(" \n ", limits) }
    error = assert_reason(:content_too_long) { HTM::Profile::Rules.content!('Maria lives in Lagos, Nigeria', limits) }
    assert_match(/29 characters; an entry holds at most 20/, error.message)
  end

  def test_sources_must_be_active_nodes
    active = node('Maria said so')
    gone = node('Maria said something else')
    gone.soft_delete!

    assert_equal [active.id], HTM::Profile::Rules.sources!([active.id.to_s, active.id])
    assert_reason(:invalid_source) { HTM::Profile::Rules.sources!(['twelve']) }
    assert_reason(:invalid_source) { HTM::Profile::Rules.sources!([0]) }
    error = assert_reason(:unknown_source) { HTM::Profile::Rules.sources!([active.id, gone.id]) }
    assert_match(/##{gone.id}/, error.message)
  end

  def test_an_instruction_needs_an_active_source
    source = node('Maria asked for metric units, always')

    assert_nil HTM::Profile::Rules.cited!('instruction', [source.id])
    assert_nil HTM::Profile::Rules.cited!('attribute', [])
    assert_reason(:instruction_without_source) { HTM::Profile::Rules.cited!('instruction', []) }
    source.soft_delete!
    assert_reason(:instruction_without_source) { HTM::Profile::Rules.cited!('instruction', [source.id]) }
  end

  # sources

  def test_a_forgotten_source_stops_counting_until_restored
    source = node('Maria is an engineer')
    source.soft_delete!

    assert_empty HTM::Profile::Sources.live([source.id])

    source.restore!

    assert_equal [source.id], HTM::Profile::Sources.live([source.id])
  end

  def test_a_source_folded_into_another_node_counts_through_it
    first = node('Maria is an engineer')
    second = node('Maria Okafor is an engineer')
    third = node('Maria Okafor is a structural engineer')
    HTM::Robots::Actions.merge_nodes(keep_id: second.id, drop_ids: [first.id])
    HTM::Robots::Actions.merge_nodes(keep_id: third.id, drop_ids: [second.id])

    assert_equal [first.id, second.id], HTM::Profile::Sources.live([first.id, second.id])

    third.soft_delete!

    assert_empty HTM::Profile::Sources.live([first.id, second.id])
  end

  def test_a_superseded_source_does_not_count
    stale = node('Maria lives in Lagos')
    current = node('Maria lives in Abuja')
    HTM::Robots::Actions.supersede_node(stale_id: stale.id, current_id: current.id, reason: 'moved')

    assert_empty HTM::Profile::Sources.live([stale.id])
  end

  # Profile

  def test_entries_have_statuses_and_counts
    source = node('Maria is an engineer')
    gone = node('Maria lives in Lagos')
    add(:identity, 'Maria Okafor is an engineer', sources: [source.id])
    lagos = add(:attribute, 'Maria Okafor lives in Lagos', sources: [gone.id])
    add(:attribute, 'Maria Okafor likes jazz')
    gone.soft_delete!

    profile = HTM::Profile.of(@maria)

    assert_equal %i[active unsupported active], profile.entries.map(&:status)
    assert_equal [gone.id], profile.entry(lagos.id).forgotten_source_ids
    assert_equal({ entries: 3, active: 2, unsupported: 1, over_limit: 0, room: 37 }, profile.counts)
  end

  def test_entries_past_the_limit_are_over_limit
    3.times { add(:attribute, "Maria Okafor likes colour #{it}") }
    limits = HTM::Profile::Limits.new(max_entries: 2, max_entry_length: 200)

    profile = HTM::Profile.of(@maria, limits:)

    assert_equal %i[active active over_limit], profile.entries.map(&:status)
    assert_equal [1, 0], [profile.excess, profile.room]
    assert_predicate profile, :full?
  end

  def test_the_context_lists_active_entries_by_kind
    instruction = node('Maria asked for metric units, always')
    add(:attribute, 'Maria Okafor likes jazz')
    add(:relationship, 'Tunde Okafor is the brother of Maria Okafor')
    add(:instruction, 'Give measurements in metric units', sources: [instruction.id])
    add(:identity, 'Maria Okafor is a structural engineer in Lagos')

    text = HTM::Profile.of(@maria).to_context

    assert_equal [
      "Profile of #{@maria.name} (person), recalled from memory:",
      '- IDENTITY: Maria Okafor is a structural engineer in Lagos',
      '- INSTRUCTION: Give measurements in metric units',
      '- RELATIONSHIP: Tunde Okafor is the brother of Maria Okafor',
      '- ATTRIBUTE: Maria Okafor likes jazz'
    ], text.lines(chomp: true)
  end

  def test_an_empty_profile_gives_no_context
    assert_equal '', HTM::Profile.of(@maria).to_context
  end

  def test_for_takes_a_profile_or_an_entity_reference
    profile = HTM::Profile.of(@maria)

    assert_same profile, HTM::Profile.for(profile)
    assert_equal @maria.id, HTM::Profile.for(@maria.name).entity.id
    assert_raises(HTM::NotFoundError) { HTM::Profile.for(named('Nobody')) }
  end

  # Writer

  def test_add_stores_the_entry_with_its_robot
    robot = HTM::Models::Robot.create(name: "profile-#{@marker}")
    entry = HTM::Profile::Writer.add(@maria, kind: 'Identity', content: "Maria Okafor\nis an engineer", robot_id: robot.id)

    assert_equal ['identity', 'Maria Okafor is an engineer', robot.id, :active],
                 [entry.kind, entry.content, entry.robot_id, entry.status]
  ensure
    robot&.destroy
  end

  def test_a_full_profile_refuses_an_add
    HTM.configure { it.profile.max_entries = 1 }
    add(:attribute, 'Maria Okafor likes jazz')

    error = assert_reason(:profile_full) { add(:attribute, 'Maria Okafor likes tea') }

    assert_match(/is full \(1 of 1 entries\): edit or remove an entry first/, error.message)
  end

  def test_a_profile_says_nothing_twice
    add(:attribute, 'Maria Okafor likes jazz')

    assert_reason(:duplicate) { add(:attribute, 'maria okafor LIKES jazz') }
    assert add(:identity, 'Maria Okafor likes jazz')
  end

  def test_edit_changes_what_is_given_and_checks_the_rules
    source = node('Maria asked for metric units')
    entry = add(:attribute, 'Maria Okafor likes jazz')

    edited = HTM::Profile::Writer.edit(entry.id, content: 'Maria Okafor likes highlife')

    assert_equal ['attribute', 'Maria Okafor likes highlife'], [edited.kind, edited.content]
    assert_reason(:instruction_without_source) { HTM::Profile::Writer.edit(entry.id, kind: :instruction) }

    edited = HTM::Profile::Writer.edit(entry.id, kind: :instruction, content: 'Use metric units', cite: [source.id])

    assert_equal ['instruction', [source.id]], [edited.kind, edited.source_node_ids]
    assert_reason(:instruction_without_source) { HTM::Profile::Writer.edit(entry.id, sources: []) }
  end

  def test_remove_and_restore
    entry = add(:attribute, 'Maria Okafor likes jazz')

    removed = HTM::Profile::Writer.remove(entry.id)

    assert_equal :removed, removed.status
    assert_empty HTM::Profile.of(@maria).entries
    assert_equal [entry.id], HTM::Profile.removed(@maria).map(&:id)
    assert_raises(HTM::NotFoundError) { HTM::Profile::Writer.edit(entry.id, content: 'x') }

    assert_equal :active, HTM::Profile::Writer.restore(entry.id).status
    assert_raises(HTM::NotFoundError) { HTM::Profile::Writer.restore(0) }
  end

  def test_restore_refuses_a_duplicate_or_a_full_profile
    entry = add(:attribute, 'Maria Okafor likes jazz')
    HTM::Profile::Writer.remove(entry.id)
    add(:attribute, 'Maria Okafor likes jazz')

    assert_reason(:duplicate) { HTM::Profile::Writer.restore(entry.id) }

    HTM.configure { it.profile.max_entries = 1 }

    assert_reason(:profile_full) { HTM::Profile::Writer.restore(entry.id) }
  end

  def test_clear_removes_every_entry_of_the_family
    duplicate = entity('M. Okafor')
    own = add(:attribute, 'Maria Okafor likes jazz')
    theirs = HTM::Profile::Writer.add(duplicate, kind: :attribute, content: 'Maria Okafor likes tea')
    duplicate.merge_into!(@maria)

    assert_equal [own.id, theirs.id].sort, HTM::Profile::Writer.clear(@maria).sort
    assert_empty HTM::Profile.of(@maria).entries
  end

  private

  def add(kind, content, sources: []) = HTM::Profile::Writer.add(@maria, kind:, content:, sources:)

  def assert_reason(reason, &)
    error = assert_raises(HTM::ProfileError, &)
    assert_equal reason, error.reason
    error
  end
end
