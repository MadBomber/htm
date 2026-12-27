# frozen_string_literal: true

require_relative '../test_helper'
require 'tmpdir'

# HTM::Domain: profile files, how they are found and how several are merged
class DomainTest < Minitest::Test
  FIXTURES = File.expand_path('../fixtures/domains', __dir__)
  ADR_021_PREDICATES = %w[works_for member_of part_of located_in founded created owns participated_in acquired succeeded].freeze

  def teardown = reset_htm_configuration

  # the general profile

  def test_the_general_profile_holds_the_five_types_and_the_ten_predicates
    general = library.profile('general')

    assert_equal %w[person organization location product event], general.entity_types.map(&:name)
    assert_equal ADR_021_PREDICATES, general.predicates.map(&:name)
    refute general.describe_in_prompt
  end

  def test_every_bundled_profile_is_valid_and_within_the_guidelines
    bundled = HTM::Domain::Library.new

    bundled.files.each_value { |file| assert_equal HTM::Domain::Checks::Report.new(errors: [], warnings: []), HTM::Domain.validate(file), file }
    assert_equal bundled.names, bundled.profiles.map(&:name)
  end

  # answers for the active profiles

  def test_the_general_profile_is_active_by_default
    assert_equal ['general'], HTM::Domain.active.profiles.map(&:name)
    assert_equal ADR_021_PREDICATES, HTM::Domain.predicates.map(&:name)
    assert_equal 'schema:worksFor', HTM::Domain.predicate(:works_for).same_as.first
    assert_nil HTM::Domain.predicate('loathes')
  end

  def test_a_predicate_is_allowed_between_its_types_only
    assert HTM::Domain.allows?(:person, :works_for, :organization)
    refute HTM::Domain.allows?('organization', 'works_for', 'person')
    refute HTM::Domain.allows?('person', 'loathes', 'person')
  end

  # merging

  def test_the_first_profile_describes_a_type_two_profiles_share
    general_first  = merged('general', 'genetics')
    genetics_first = merged('genetics', 'general')

    assert_equal %w[person organization location product event gene disease], general_first.type_names
    assert_equal %w[gene disease event person organization location product], genetics_first.type_names
    assert_match(/conference/, general_first.entity_types.find { it.name == 'event' }.description)
    assert_match(/genome/, genetics_first.entity_types.find { it.name == 'event' }.description)
  end

  def test_a_shared_predicate_allows_what_either_profile_allows_and_nothing_else
    active = merged('general', 'genetics')

    assert active.allows?('gene', 'part_of', 'gene')
    assert active.allows?('location', 'part_of', 'location')
    refute active.allows?('gene', 'part_of', 'location'), 'no profile allows this pair'
    assert_match(/component/, active.predicate('part_of').description)
  end

  def test_types_are_described_unless_their_profile_says_not_to
    assert_empty merged('general').described_types
    assert_equal %w[gene disease], merged('general', 'genetics').described_types.map(&:name)
    assert_equal 'gene: A gene or its protein product, e.g. HMGN1', merged('genetics').described_types.first.to_line
  end

  def test_merged_profiles_are_read_once_until_reloaded
    first = merged('genetics')

    assert_same first, merged('genetics')
    HTM::Domain.reload!
    refute_same first, merged('genetics')
  end

  # what a profile file states

  def test_a_profile_keeps_what_later_steps_need
    genetics = library.profile(:genetics)

    assert_equal ['mesh', %w[hgnc mesh]], [genetics.tag_vocabulary.name, genetics.authorities.map(&:name)]
    assert_equal ['biolink:Disease', 'umls:Disease or Syndrome'], genetics.entity_types[1].same_as
    assert genetics.describe_in_prompt
  end

  def test_a_profile_is_built_from_every_key_of_its_file
    data = { 'name' => 'full', 'description' => 'All keys', 'describe_in_prompt' => false,
             'entity_types' => [{ 'name' => 'gene', 'description' => 'A gene' }],
             'predicates' => [{ 'name' => 'part_of', 'subject' => ['gene'], 'object' => ['gene'] }],
             'tag_vocabulary' => { 'name' => 'mesh', 'max_depth' => 3 }, 'authorities' => ['hgnc'],
             'frontmatter' => { 'genes' => { 'entities' => 'gene' } }, 'annotator' => 'pubtator' }
    full = HTM::Domain::Profile.from(data)

    assert_equal ['full', 'All keys', false], [full.name, full.description, full.describe_in_prompt]
    assert_equal [%w[gene], %w[part_of], %w[hgnc]], [full.entity_types.map(&:name), full.predicates.map(&:name), full.authorities.map(&:name)]
    assert_equal ['mesh', 3, 'gene', 'pubtator'],
                 [full.tag_vocabulary.name, full.tag_vocabulary.max_depth, full.frontmatter.first.entities, full.annotator.name]
  end

  def test_a_profile_may_leave_out_everything_but_its_name_and_types
    least = HTM::Domain::Profile.from({ 'name' => 'least', 'entity_types' => [{ 'name' => 'gene' }] })

    assert least.describe_in_prompt
    assert_equal [nil, nil, nil], [least.description, least.tag_vocabulary, least.annotator]
    assert_equal [[], [], []], [least.predicates, least.authorities, least.frontmatter]
  end

  # finding files

  def test_a_user_profile_takes_the_place_of_a_bundled_one
    with_profile('general.yaml', "name: general\nentity_types: [{name: widget}]\n") do |dir|
      assert_equal ['widget'], HTM::Domain.library(dir).profile('general').entity_types.map(&:name)
      assert_equal HTM::Domain::Library.new.names, HTM::Domain.library(dir).names
    end
  end

  def test_an_unknown_profile_names_the_ones_there_are
    error = assert_raises(HTM::DomainError) { library.profile('../secrets') }

    assert_equal 'Unknown domain profile "../secrets" (available: biomedical, general, genetics, pubtator)', error.message
  end

  def test_a_profile_must_be_called_what_its_file_is_called
    with_profile('law.yml', "name: legal\n") do |dir|
      assert_match(/calls itself "legal"/, assert_raises(HTM::DomainError) { HTM::Domain.library(dir).profile('law') }.message)
    end
  end

  # reading safely

  def test_a_profile_file_cannot_create_objects
    ["--- !ruby/object:Object {}\n", "name: :law\n", "name: &a law\ndescription: *a\n", "name: [\n"].each do |yaml|
      with_profile('law.yml', yaml) do |dir|
        assert_match(/Cannot read domain profile/, assert_raises(HTM::DomainError) { HTM::Domain.validate("#{dir}/law.yml") }.message, yaml)
      end
    end
  end

  def test_a_missing_file_is_a_domain_error
    assert_raises(HTM::DomainError) { HTM::Domain.validate('/no/such/profile.yml') }
  end

  private

  def library = HTM::Domain.library(FIXTURES)

  def merged(*names) = HTM::Domain.merged(names, path: FIXTURES)

  def with_profile(name, yaml)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, name), yaml)
      yield dir
    end
  end
end
