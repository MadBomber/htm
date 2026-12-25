# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require_relative '../../bench/lib/htm_bench'
require_relative '../../bench/lib/htm_bench/domain_run'

# The options of bench/bin/domain and the methods section, without a database
class BenchDomainRunOptionsTest < Minitest::Test
  B = HTM::Bench

  def test_options
    options = B::DomainRun.parse(%w[--profiles biomedical,general --tag-mode controlled --import mesh:vocabulary:mesh:a:b.gz --no-llm one.md two.md])

    assert_equal [%w[one.md two.md], %w[biomedical general], 'controlled', [['mesh', 'vocabulary', 'mesh', 'a:b.gz']], false, false],
                 options.deconstruct.first(6)
    assert_equal [['general'], 'free', true], B::DomainRun.parse(%w[one.md]).to_h.values_at(:profiles, :tag_mode, :llm)
    assert_raises(OptionParser::MissingArgument) { B::DomainRun.parse([]) }
  end

  def test_the_methods_section_ends_at_the_next_heading_of_its_level
    chunks = ["# Results\ntext", "# Materials and Methods\ntext", "## Statistics\ntext", 'more text', "# Discussion\nThe method works."]

    assert_equal [false, true, true, true, false], B::Sections.methods(chunks)
  end
end

# The figures of a small collection
class BenchDomainFiguresTest < Minitest::Test
  include EntityTestSupport

  def setup
    super
    HTM.config.domain.profiles = %w[biomedical]
    @source = HTM::Models::FileSource.create(file_path: "/tmp/#{@marker}.md")
    @results, @methods = ["# Results\nHMGN1", "# Methods\nBuffer"].each_with_index.map do |text, position|
      node(text, source_id: @source.id, chunk_position: position)
    end
    @figures = HTM::Bench::DomainFigures.new([@source])
  end

  def teardown
    super
    @source&.delete
  end

  def test_propositions_are_counted_by_part_and_by_what_they_could_state
    gene, disease, other = [%w[HMGN1 gene], %w[Trisomy disease], %w[Mouse species]].map { |name, type| entity(name, type:) }
    { 'both' => [gene, disease], 'one' => [gene], 'unrelated' => [gene, other] }.each do |text, named|
      fact = proposition(text, @results)
      named.each { mention(fact, it) }
    end
    proposition('rinsed', @methods)

    assert_equal({ 'methods' => { 'propositions' => 1, 'two_or_more_entities' => 0.0, 'a_predicate_allows' => 0.0 },
                   'other' => { 'propositions' => 3, 'two_or_more_entities' => 0.667, 'a_predicate_allows' => 0.333 } }, @figures.relations)
  end

  def test_a_predicate_may_hold_in_either_direction_but_not_across_unlisted_types
    assert @figures.allowed?(%w[disease gene])
    refute @figures.allowed?(%w[gene species])
    refute @figures.allowed?(%w[gene])
  end

  def test_the_tags_of_a_file_are_those_of_its_chunks
    HTM::Models::NodeTag.link_names(node_id: @results.id, names: ['invented:marker'])

    assert_equal({ "#{@marker}.md" => ['invented:marker'] }, @figures.tags['of_one_file_only'])
  ensure
    HTM::Models::Tag.where(name: 'invented:marker').delete
  end
end
