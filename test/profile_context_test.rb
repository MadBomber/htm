# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'

# HTM::Profile::Context and WorkingMemory#assemble_context(profile:): the
# profile goes first, outside eviction, within the token budget. No database.
class ProfileContextTest < Minitest::Test
  Person = Struct.new(:id, :name, :entity_type)

  WORDS = ->(text) { text.split.size }

  def setup
    @wm = HTM::WorkingMemory.new(max_tokens: 1000)
    @wm.add('note', 'Beam load notes for the Lagos bridge', token_count: 10)
  end

  # Context.block, counting words

  def test_a_block_that_fits_shows_every_line
    block = HTM::Profile::Context.block('Profile:', ['- A: one two', '- B: three'], 10, counter: WORDS)

    assert_equal ["Profile:\n- A: one two\n- B: three", 8, 2, 0], block.to_h.values_at(:text, :token_count, :shown, :dropped)
  end

  def test_a_block_drops_whole_lines_from_the_end
    block = HTM::Profile::Context.block('Profile:', ['- A: one two', '- B: three'], 5, counter: WORDS)

    assert_equal ["Profile:\n- A: one two", 5, 1, 1], block.to_h.values_at(:text, :token_count, :shown, :dropped)
  end

  def test_a_block_is_empty_when_not_even_one_line_fits
    block = HTM::Profile::Context.block('Profile:', ['- A: one two'], 3, counter: WORDS)

    assert_predicate block, :empty?
    assert_equal [0, 0, 1], block.to_h.values_at(:token_count, :shown, :dropped)
  end

  def test_a_block_without_lines_or_budget
    assert_predicate HTM::Profile::Context.block('Profile:', [], 10, counter: WORDS), :empty?
    assert_equal 2, HTM::Profile::Context.block('Profile:', ['- A: x' * 50], nil, counter: WORDS).text.lines.size
  end

  # assemble_context(profile:)

  def test_without_a_profile_the_context_is_unchanged
    assert_equal @wm.assemble_context(strategy: :recent), @wm.assemble_context(strategy: :recent, profile: nil)
    assert_equal 'Beam load notes for the Lagos bridge', @wm.assemble_context(strategy: :recent)
  end

  def test_the_profile_goes_ahead_of_the_memories
    context = @wm.assemble_context(strategy: :recent, profile:)

    assert_equal "#{profile.to_context}\n\nBeam load notes for the Lagos bridge", context
  end

  def test_the_profile_is_counted_against_the_budget
    budget = profile.context_block.token_count + 9

    assert_equal profile.to_context, @wm.assemble_context(strategy: :recent, max_tokens: budget, profile:)
    assert_includes @wm.assemble_context(strategy: :recent, max_tokens: budget + 1, profile:), 'Beam load'
  end

  def test_the_profile_is_not_part_of_working_memory
    @wm.assemble_context(strategy: :recent, profile:)

    assert_equal [1, 10], [@wm.node_count, @wm.token_count]
  end

  def test_a_profile_too_long_for_the_budget_is_cut_and_leaves_no_room_for_memories
    budget = HTM.count_tokens(profile.to_context.lines.first(2).join.chomp) + 1

    context = assert_logged(/1 of 2 entries left out/) { @wm.assemble_context(strategy: :recent, max_tokens: budget, profile:) }

    assert_equal profile.to_context.lines.first(2).join.chomp, context
    assert_operator HTM.count_tokens(context), :<=, budget
  end

  def test_a_profile_without_active_entries_adds_nothing
    empty = HTM::Profile.new(entity: person, entries: [], limits:)

    assert_equal 'Beam load notes for the Lagos bridge', @wm.assemble_context(strategy: :recent, profile: empty)
  end

  private

  def limits = HTM::Profile::Limits.new(max_entries: 40, max_entry_length: 200)

  def person = Person.new(1, 'Maria Okafor', 'person')

  def profile
    entries = [entry(1, 'attribute', 'Maria Okafor works in metric units'),
               entry(2, 'identity', 'Maria Okafor is a structural engineer in Lagos')]
    @profile ||= HTM::Profile.new(entity: person, limits:, entries:)
  end

  def entry(id, kind, content)
    HTM::Profile::Entry.new(id:, entity_id: 1, kind:, content:, source_node_ids: [], forgotten_source_ids: [],
                            status: :active, robot_id: nil, created_at: nil, updated_at: nil)
  end

  def assert_logged(pattern, &)
    messages = []
    logger = HTM.logger
    result = logger.stub(:warn, ->(message) { messages << message }, &)

    assert(messages.any? { it.match?(pattern) }, "expected a warning matching #{pattern}, got #{messages.inspect}")
    result
  end
end
