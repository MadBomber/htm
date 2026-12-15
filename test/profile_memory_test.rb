# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM's profile API (HTM::ProfileMemory) and what the entity lifecycle
# (merge, unmerge, forget, delete, remove) does to a profile
class ProfileMemoryTest < Minitest::Test
  include EntityTestSupport

  def setup
    super
    @htm = HTM.new(robot_name: "profile-memory-#{@marker}")
    @maria = entity('Maria Okafor')
  end

  def teardown
    HTM::Models::Robot.where(name: "profile-memory-#{@marker}").delete if database_available? && @marker
    super
  end

  # API

  def test_add_and_read_a_profile_by_name_alias_or_id
    @maria.add_alias(named('Dr. Okafor'))
    source = node('Maria said: always give measurements in metric units')

    added = @htm.profile_add(@maria.name, kind: :instruction, content: 'Give measurements in metric units', sources: [source.id])

    assert_equal ['instruction', [source.id], @htm.robot_id, :active], added.values_at(:kind, :source_node_ids, :robot_id, :status)
    [@maria.name, named('Dr. Okafor'), @maria.id, @maria].each do |ref|
      assert_equal([added[:id]], @htm.profile(ref)[:entries].map { it[:id] })
    end
  end

  def test_the_profile_hash
    @htm.profile_add(@maria.name, kind: :identity, content: 'Maria Okafor is a structural engineer')

    view = @htm.profile(@maria.name)

    assert_equal({ id: @maria.id, name: @maria.name, type: 'person' }, view[:entity])
    assert_equal({ max_entries: 40, max_entry_length: 200 }, view[:limits])
    assert_equal({ entries: 1, active: 1, unsupported: 0, over_limit: 0, room: 39 }, view[:counts])
    refute view.key?(:removed)
  end

  def test_edit_remove_and_restore_by_entry_id
    id = @htm.profile_add(@maria.name, kind: :attribute, content: 'Maria Okafor likes jazz')[:id]

    assert_equal 'Maria Okafor likes highlife', @htm.profile_edit(id, content: 'Maria Okafor likes highlife')[:content]
    assert_equal :removed, @htm.profile_remove(id)[:status]
    assert_equal([id], @htm.profile(@maria.name, removed: true)[:removed].map { it[:id] })
    assert_equal :active, @htm.profile_restore(id)[:status]
    %i[profile_edit profile_remove profile_restore].each do |method|
      assert_raises(HTM::ValidationError) { @htm.send(method, 'twelve') }
    end
  end

  def test_a_refused_write_says_why
    error = assert_raises(HTM::ProfileError) do
      @htm.profile_add(@maria.name, kind: :instruction, content: 'Give measurements in metric units')
    end

    assert_equal :instruction_without_source, error.reason
    assert_kind_of HTM::ValidationError, error
  end

  def test_an_unknown_entity_is_not_found
    assert_raises(HTM::NotFoundError) { @htm.profile(named('Nobody')) }
    assert_raises(HTM::NotFoundError) { @htm.profile_add(named('Nobody'), kind: :identity, content: 'x') }
  end

  def test_profile_context_and_assemble_context
    @htm.profile_add(@maria.name, kind: :identity, content: 'Maria Okafor is a structural engineer in Lagos')
    @htm.working_memory.add('beam', 'Beam load notes', token_count: 3)

    text = @htm.profile_context(@maria.name)

    assert_equal "Profile of #{@maria.name} (person), recalled from memory:\n" \
                 '- IDENTITY: Maria Okafor is a structural engineer in Lagos', text
    assert_equal "#{text}\n\nBeam load notes", @htm.working_memory.assemble_context(strategy: :recent, profile: @maria.name)
  end

  # merge_entities / unmerge_entity

  def test_a_merge_reads_the_target_entries_first_and_unmerge_undoes_it
    duplicate = entity('M. Okafor')
    theirs = @htm.profile_add(duplicate.name, kind: :attribute, content: 'Maria Okafor likes tea')[:id]
    own = @htm.profile_add(@maria.name, kind: :attribute, content: 'Maria Okafor likes jazz')[:id]

    @htm.merge_entities(duplicate.name, into: @maria.name)

    assert_equal [own, theirs], ids(@maria.name)
    later = @htm.profile_add(@maria.name, kind: :identity, content: 'Maria Okafor is an engineer')[:id]

    @htm.unmerge_entity(duplicate.name)

    assert_equal [theirs], ids(duplicate.name)
    assert_equal [own, later], ids(@maria.name)
  end

  def test_a_merge_past_the_limit_succeeds_and_marks_the_excess
    HTM.configure { it.profile.max_entries = 2 }
    duplicate = entity('M. Okafor')
    2.times { @htm.profile_add(duplicate.name, kind: :attribute, content: "Maria Okafor likes tea #{it}") }
    own = @htm.profile_add(@maria.name, kind: :attribute, content: 'Maria Okafor likes jazz')[:id]

    @htm.merge_entities(duplicate.name, into: @maria.name)
    view = @htm.profile(@maria.name)

    assert_equal own, view[:entries].first[:id]
    assert_equal(%i[active active over_limit], view[:entries].map { it[:status] })
    refute_includes @htm.profile_context(@maria.name), 'tea 1'
    error = assert_raises(HTM::ProfileError) { @htm.profile_add(@maria.name, kind: :attribute, content: 'More') }
    assert_match(/is 1 over its limit of 2 entries/, error.message)

    @htm.profile_remove(own)

    assert_equal(%i[active active], @htm.profile(@maria.name)[:entries].map { it[:status] })
  end

  # forget_entity / delete_entity / remove_entity

  def test_forget_entity_removes_the_profile_and_restoring_nodes_does_not_bring_it_back
    memory = node('Maria Okafor visited the site')
    mention(memory, @maria)
    id = @htm.profile_add(@maria.name, kind: :identity, content: 'Maria Okafor is an engineer', sources: [memory.id])[:id]

    assert_equal [memory.id], @htm.forget_entity(@maria.name, confirm: :confirmed)
    assert_empty @htm.profile(@maria.name)[:entries]

    @htm.restore(memory.id)

    assert_empty @htm.profile(@maria.name)[:entries]
    assert_equal :active, @htm.profile_restore(id)[:status]
  end

  def test_delete_entity_is_refused_while_it_has_a_profile
    id = @htm.profile_add(@maria.name, kind: :identity, content: 'Maria Okafor is an engineer')[:id]

    error = assert_raises(HTM::EntityError) { @htm.delete_entity(@maria.name) }

    assert_match(/has a profile of 1 entry \(##{id}\); remove it \(profile_remove\) first/, error.message)
    @htm.profile_remove(id)
    assert_equal @maria.id, @htm.delete_entity(@maria.name)[:id]
  end

  def test_remove_entity_leaves_the_profile_alone
    memory = node('Maria Okafor visited the site')
    mention(memory, @maria)
    @htm.profile_add(@maria.name, kind: :identity, content: 'Maria Okafor is an engineer', sources: [memory.id])

    @htm.remove_entity(memory.id, @maria.name)

    assert_equal([:active], @htm.profile(@maria.name)[:entries].map { it[:status] })
  end

  private

  def ids(name) = @htm.profile(name)[:entries].map { it[:id] }
end
