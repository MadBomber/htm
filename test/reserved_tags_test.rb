# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

# HTM::ReservedTags: tags an application owns, which the models and the robot teams leave alone (#202)
class ReservedTagsTest < Minitest::Test
  TAGS    = HTM::ReservedTags
  ACTIONS = HTM::Robots::Actions

  def setup
    skip_without_database
    configure_htm_with_mocks
    @home  = "reserved-#{SecureRandom.hex(4)}"
    @other = "#{@home}-other"
    HTM.configure { |config| config.reserved_tag_prefixes = ->(namespace) { namespace == @home ? ['notes'] : [] } }
  end

  def teardown
    return unless @home

    %i[nodes tags robots].each { HTM.db[it].where(namespace: [@home, @other]).delete }
    HTM.reset_configuration!
    configure_htm_with_mocks
  end

  # prefixes

  def test_a_tag_is_reserved_when_it_is_a_prefix_or_below_one
    reserved = TAGS.build(%w[notes: a:b])

    assert_equal %w[notes a:b], reserved.prefixes
    assert_equal %w[notebook a a:bc], reserved.without(%w[notes notes:garden notebook a a:b a:b:c a:bc])
  end

  def test_a_prefix_no_tag_could_begin_with_is_refused
    ['', 'Notes', 'a b', 'notes::', nil].each { |bad| assert_raises(HTM::ValidationError) { TAGS.build([bad]) } }
  end

  def test_the_setting_holds_everywhere_and_the_callable_in_its_namespace
    HTM.configure { it.tag.reserved_prefixes = ['filed'] }

    assert_equal %w[filed notes], TAGS.of(@home).prefixes
    assert_equal %w[filed], TAGS.of(@other).prefixes
    assert_equal %w[filed], within(@other) { TAGS.here.prefixes }
  end

  def test_settings_are_checked
    assert_raises(HTM::ValidationError) { HTM.configure { it.reserved_tag_prefixes = ['notes'] } }
    HTM.configuration.reserved_tag_prefixes = nil
    HTM.configuration.tag.reserved_prefixes = ['Not a tag']

    assert_raises(HTM::ValidationError) { HTM.configuration.validate_settings! }
  end

  def test_nothing_is_reserved_by_default
    HTM.configuration.reserved_tag_prefixes = nil

    assert_empty TAGS.here.prefixes
    assert_equal 'FALSE', TAGS.sql('tags')
  end

  def test_each_namespace_has_its_own_when_several_are_read
    within(@home) { node('a', 'notes:garden', 'plant') }
    within(@other) { node('b', 'notes:garden') }
    scope = HTM::Namespace::Scope.new(home: @other, reads: [@home, @other])

    found = HTM::Namespace.using(scope) { HTM.db[:tags].where(Sequel.lit(TAGS.sql('tags'))).select_map(:namespace) }

    assert_equal [@home], found
    everywhere = HTM::Namespace.using(scope.with(reads: :all)) { TAGS.sql('tags') }

    assert_includes everywhere, @home
  end

  # what a model is shown, and what is taken from its answer

  def test_examples_leave_them_out_and_still_fill_the_sample
    within(@home) do
      node('a', 'plant:fern', 'plant:moss')
      node('b', 'notes:one', 'notes:two', 'notes:three')

      assert_equal %w[plant:fern plant:moss], HTM::TagUsage.sample_names(limit: 2).sort
      assert_equal %w[plant:fern plant:moss], HTM::LongTermMemory.new(HTM::Database.default_config).popular_tags(limit: 2).map { it[:name] }.sort
    end
  end

  def test_a_model_cannot_answer_with_one_but_the_application_can_add_it
    HTM.configure { |config| config.tag_extractor = ->(_text, _names) { "notes:garden\nplant:fern" } }

    assert_equal %w[plant:fern], within(@home) { HTM::TagService.extract('ferns') }
    assert_equal %w[notes:garden plant:fern], within(@other) { HTM::TagService.extract('ferns') }
    assert_equal %w[notes:garden], within(@home) { node('a', 'notes:garden').tag_names }
  end

  # the robot teams

  def test_the_curator_makes_no_pair_with_one
    within(@home) do
      node('a', 'notes:gardens', 'notes:garden', 'plant:ferns', 'plant:fern')
      curator = HTM::Robots::Teams::TagCurator.new

      assert_equal([%w[plant:fern plant:ferns]], curator.pending(10).map { it.values_at(:a, :b).sort })
    end
  end

  def test_merging_is_refused_from_into_and_below
    within(@home) do
      node('a', 'notes:garden', 'plant:fern', 'x:garden')

      [%w[notes plant], %w[notes:garden plant:garden], %w[plant:fern notes:fern], %w[x notes]].each do |from, into|
        error = assert_raises(ArgumentError) { ACTIONS.merge_tags(from:, into:) }
        assert_match(/is a reserved tag/, error.message)
      end
      assert_equal 1, ACTIONS.merge_tags(from: 'x:garden', into: 'plant:garden')[:links_moved]
    end
  end

  def test_the_archivist_neither_groups_by_one_nor_gives_it_to_a_digest
    within(@home) do
      nodes = %w[a b c].map { node(it, 'notes:garden:deep', 'plant') }
      HTM::Models::Node.where(id: nodes.map(&:id)).update(last_accessed: Time.now - (400 * 86_400))
      groups = HTM::Robots::Teams::Archivist.new.pending(5)

      assert_equal [{ tag: 'plant', node_ids: nodes.map(&:id).sort }], groups
      assert_equal %w[plant], ACTIONS.shared_tags(nodes)
      refute_includes HTM::Robots::NodeBrief.entry(nodes.first), 'notes'
    end
  end

  def test_they_do_not_count_as_tags_two_memories_share
    within(@home) do
      ids    = [node('a', 'notes:garden', 'plant:fern'), node('b', 'notes:house', 'plant:moss')].map(&:id)
      paths  = ids.map { HTM.db.fetch(HTM::Models::Tag.paths_sql(it, except: TAGS.sql('path_tags'))).select_map(:path).sort }
      vector = HTM::SqlBuilder.sanitize_embedding([1.0, 0.5])
      HTM.db[:nodes].where(id: ids).update(embedding: vector, embedding_dimension: 2)
      rows = HTM::Robots::Neighbors.unreviewed_with_nearest(Sequel.lit('TRUE'), limit: 5, neighbors: 1)

      assert_equal [%w[plant plant:fern], %w[plant plant:moss]], paths
      assert_equal([1, 1], rows.map { it[:shared_tags] })
    end
  end

  # HTM::TagPropagation.withdraw

  def test_withdraw_takes_lost_tags_off_the_propositions
    within(@home) do
      source = node('source', 'notes:garden', 'plant')
      other = node('other', 'notes:garden')
      own = proposition('own', source)
      shared = proposition('shared', source, other)
      left = proposition('left', source)
      HTM::TagPropagation.to_propositions(source.id)

      assert_equal 1, HTM::TagPropagation.withdraw(source.id, %w[notes:garden], except: [left.id])
      assert_equal([%w[plant], %w[notes:garden plant], %w[notes:garden plant]], [own, shared, left].map { it.tag_names.sort })
      assert_equal %w[notes:garden plant], source.tag_names.sort

      HTM::TagPropagation.to_propositions(source.id)

      assert_equal %w[notes:garden plant], own.tag_names.sort, 'the source has it again'
    end
  end

  def test_withdraw_without_names_or_exceptions
    within(@home) do
      source = node('source', 'plant')
      fact   = proposition('fact', source)
      HTM::TagPropagation.to_propositions(source.id)

      assert_equal 0, HTM::TagPropagation.withdraw(source.id, [])
      assert_equal 1, HTM::TagPropagation.withdraw(source.id, ['plant'])
      assert_empty fact.tag_names
    end
  end

  private

  def within(namespace, &) = HTM.with_namespace(namespace, &)

  def node(text, *tags, **attributes)
    HTM::Models::Node.create(content: "#{text} #{@home}", token_count: 1, **attributes).tap { it.add_tags(tags) }
  end

  def proposition(text, *sources)
    node(text, epistemic_status: 'extracted').tap do |fact|
      sources.each { HTM::Models::NodeLink.link(from: fact.id, to: it.id, kind: :derived_from, process: :proposition_job) }
    end
  end
end
