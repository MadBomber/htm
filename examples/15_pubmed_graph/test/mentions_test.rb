# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/crew/mentions'

class MentionsTest < Minitest::Test
  def mentions(*names)
    entities = names.each_with_index.map { |name, i| { id: i + 1, name:, entity_type: 'chemical', merged_into_id: nil } }
    Atlas::Crew::Mentions.new(AtlasTestRows.dataset(entities:, aliases: [], mentions: entities.map { { node_id: 1, entity_id: it[:id] } }))
  end

  def test_the_whole_name_comes_before_a_longer_one
    assert_equal 'cytarabine', mentions('high dose cytarabine', 'cytarabine').entity('Cytarabine').name
  end

  def test_part_of_a_name_finds_the_entity
    assert_equal 'gemtuzumab ozogamicin', mentions('cytarabine', 'gemtuzumab ozogamicin').entity('gemtuzumab').name
  end

  def test_an_unknown_name_finds_nothing
    assert_nil mentions('cytarabine').entity('aspirin')
    assert_nil mentions('cytarabine').entity(' ')
  end
end
