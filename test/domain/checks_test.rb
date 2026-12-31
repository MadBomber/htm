# frozen_string_literal: true

require_relative '../test_helper'

# HTM::Domain::Checks: what is reported about a profile file
class DomainChecksTest < Minitest::Test
  Checks = HTM::Domain::Checks
  TYPES  = [{ 'name' => 'gene' }, { 'name' => 'disease' }].freeze

  # each change to a valid profile, and the errors it gives
  PROBLEMS = {
    { 'name' => nil } => ['profile: unusable name nil'],
    { 'name' => '../x' } => ['profile: unusable name "../x"'],
    { 'colour' => ['hgnc'] } =>
      ['profile: unknown key "colour" (known: name, description, describe_in_prompt, entity_types, predicates, tag_vocabulary, authorities, frontmatter, annotator)'],
    { 'entity_types' => 'gene' } => ['profile: unusable entity_types "gene"'],
    { 'authorities' => 'hgnc' } => ['profile: unusable authorities "hgnc"'],
    { 'describe_in_prompt' => 'no' } => ['profile: unusable describe_in_prompt "no"'],
    { 'predicates' => [], 'entity_types' => [{ 'name' => 'Cell Type' }] } => ['entity type "Cell Type": unusable name "Cell Type"'],
    { 'predicates' => [], 'entity_types' => [{ 'description' => 'x' }] } => ['entity type nil: name is missing'],
    { 'entity_types' => TYPES + TYPES.first(1) } => ['entity type "gene" is defined twice'],
    { 'predicates' => [{ 'name' => 'treats', 'subject' => ['gene'] }] } => ['predicate "treats": object is missing'],
    { 'predicates' => [{ 'name' => 'treats', 'subject' => ['gene'], 'object' => [] }] } => ['predicate "treats": unusable object []'],
    { 'predicates' => [{ 'name' => 'treats', 'subject' => ['drug'], 'object' => %w[disease drug] }] } =>
      ['predicate "treats": "drug" is not an entity type of this profile']
  }.freeze

  PROBLEMS.each_with_index do |(change, expected), index|
    define_method("test_problem_#{index}_#{change.keys.last}") do
      assert_equal expected, Checks.errors(valid.merge(change))
    end
  end

  def test_a_valid_profile_has_no_errors
    assert_predicate Checks.report(valid), :ok?
    assert_empty Checks.errors('name' => 'empty')
  end

  def test_a_profile_that_is_not_a_mapping
    assert_equal ['a profile is a mapping with a name and entity_types'], Checks.errors(['gene'])
  end

  def test_a_very_large_profile_is_usable_with_a_warning
    report = Checks.report(valid.merge('entity_types' => TYPES + Array.new(19) { { 'name' => "type_#{it}" } }))

    assert_predicate report, :ok?
    assert_equal ['21 entity_types: a small extraction model copes with about 20'], report.warnings
  end

  private

  def valid
    { 'name' => 'genetics', 'entity_types' => TYPES,
      'predicates' => [{ 'name' => 'causes', 'subject' => ['gene'], 'object' => ['disease'] }] }
  end
end
