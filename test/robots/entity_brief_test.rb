# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'

# HTM::Robots::EntityBrief: how the entity curator's robot reads an entity
class RobotsEntityBriefTest < Minitest::Test
  include EntityTestSupport

  BRIEF = HTM::Robots::EntityBrief

  def test_entry_shows_type_aliases_mentions_and_samples
    alice = entity('Alice Chen')
    alice.add_alias(named('Dr. Chen'))
    mention(node("Alice   Chen\njoined Globex"), alice)

    assert_equal "- id #{alice.id}: #{alice.name} (person; also: #{named('Dr. Chen')}; in 1 memories) " \
                 "e.g. \"Alice Chen joined Globex #{@marker}\"", BRIEF.entry(alice)
  end

  def test_samples_are_few_and_short
    globex = entity('Globex', type: 'organization')
    3.times { mention(node("Globex #{it} #{'x' * 300}"), globex) }

    samples = BRIEF.samples(globex).split('; ')

    assert_equal BRIEF::SAMPLES, samples.size
    assert_equal BRIEF::SAMPLE_LENGTH + 2, samples.first.length
  end

  def test_lines_keep_the_given_order_and_survive_a_vanished_entity
    alice = entity('Alice Chen')
    adam  = entity('Adam Chen')

    first, *lines, last = BRIEF.lines([adam.id, 0, alice.id]).lines(chomp: true)

    assert_equal ["- id #{adam.id}: #{adam.name} (person; in 0 memories) e.g. ", '- id 0: (no longer there)'], lines.first(2)
    assert_match(/\A- id #{alice.id}: /, lines.last)
    assert_equal [HTM::Material::OPEN, HTM::Material::CLOSE], [first, last]
  end
end
