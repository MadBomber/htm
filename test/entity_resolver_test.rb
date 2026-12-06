# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::EntityResolver: exact, alias and fuzzy resolution, and linking mentions
class EntityResolverTest < Minitest::Test
  include EntityTestSupport

  # resolve

  def test_resolve_creates_an_entity_for_a_new_name
    resolved = HTM::EntityResolver.resolve(name: named('Alice Chen'), type: :person)

    assert_equal [named('Alice Chen'), 'person'], [resolved.name, resolved.entity_type]
    assert_empty resolved.aliases
  end

  def test_resolve_reuses_an_entity_whatever_the_case
    alice = entity('Alice Chen')

    resolved = HTM::EntityResolver.resolve(name: named('ALICE  CHEN'), type: 'Person')

    assert_equal alice.id, resolved.id
  end

  def test_resolve_keeps_types_apart
    organization = entity('Globex', type: 'organization')

    product = HTM::EntityResolver.resolve(name: named('Globex'), type: :product)

    refute_equal organization.id, product.id
  end

  def test_resolve_records_a_differing_surface_text_as_an_alias
    resolved = HTM::EntityResolver.resolve(name: named('Alice Chen'), type: :person, surface_text: named('Dr. Chen'))

    assert_equal [named('Dr. Chen')], resolved.aliases
  end

  def test_resolve_follows_an_alias
    alice = entity('Alice Chen')
    alice.add_alias(named('Dr. Chen'))

    resolved = HTM::EntityResolver.resolve(name: named('Dr. Chen'), type: :person)

    assert_equal alice.id, resolved.id
  end

  def test_resolve_follows_a_merged_name_to_its_canonical_entity
    alice = entity('Alice Chen')
    entity('A. Chen').merge_into!(alice)

    resolved = HTM::EntityResolver.resolve(name: named('A. Chen'), type: :person)

    assert_equal alice.id, resolved.id
  end

  def test_resolve_creates_a_new_entity_for_an_ambiguous_alias
    alice = entity('Alice Chen')
    wei = entity('Wei Chen')
    [alice, wei].each { it.add_alias(named('Dr. Chen')) }

    resolved = HTM::EntityResolver.resolve(name: named('Dr. Chen'), type: :person)

    refute_includes [alice.id, wei.id], resolved.id
    assert_equal named('Dr. Chen'), resolved.name
  end

  def test_resolve_rejects_blank_names_and_unknown_types
    assert_raises(HTM::EntityError) { HTM::EntityResolver.resolve(name: '  ', type: :person) }
    assert_raises(HTM::EntityError) { HTM::EntityResolver.resolve(name: named('March'), type: :date) }
  end

  def test_create_falls_back_to_the_entity_another_process_created
    alice = entity('Alice Chen')

    created = HTM::EntityResolver.new(name: alice.name, type: :person).send(:create)

    assert_equal alice.id, created.id
  end

  # fuzzy resolution

  def test_exact_resolution_never_consults_fuzzy_candidates
    entity('Alice Chen')

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    assert_equal named('Alice Chenn'), resolved.name
  end

  def test_fuzzy_resolution_picks_the_single_similar_entity
    alice = entity('Alice Chen')
    use_resolution(:fuzzy, threshold: 0.6)

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    assert_equal alice.id, resolved.id
    assert_equal [named('Alice Chenn')], alice.aliases
  end

  def test_fuzzy_resolution_never_merges_an_ambiguous_name
    candidates = [entity('Alice Chen'), entity('Alice Cheng')]
    use_resolution(:auto, threshold: 0.6)

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    refute_includes candidates.map(&:id), resolved.id
  end

  def test_fuzzy_resolution_never_asks_the_disambiguator
    entity('Alice Chen')
    entity('Alice Cheng')
    use_resolution(:fuzzy, threshold: 0.6)
    asked = disambiguate { 0 }

    HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    assert_empty asked
  end

  # auto resolution

  def test_auto_resolution_picks_a_single_candidate_without_the_disambiguator
    alice = entity('Alice Chen')
    use_resolution(:auto, threshold: 0.6)
    asked = disambiguate { 0 }

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    assert_equal alice.id, resolved.id
    assert_empty asked
  end

  def test_auto_resolution_prefers_an_exact_name_and_an_alias_to_asking
    alice = entity('Alice Chen')
    entity('Alice Cheng').add_alias(named('Alice Chenn'))
    use_resolution(:auto, threshold: 0.6)
    asked = disambiguate { 0 }

    assert_equal alice.id, HTM::EntityResolver.resolve(name: alice.name, type: :person).id
    assert_equal named('Alice Cheng'), HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person).name
    assert_empty asked
  end

  def test_auto_resolution_asks_the_disambiguator_to_pick_among_several
    alice = entity('Alice Chen')
    cheng = entity('Alice Cheng')
    use_resolution(:auto, threshold: 0.6)
    asked = disambiguate { cheng.id }

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person, surface_text: named('Dr. Chenn'),
                                           context: 'Dr. Chenn of Globex')

    mention, context, candidates = asked.first

    assert_equal cheng.id, resolved.id
    assert_equal [{ name: named('Alice Chenn'), type: 'person', surface_text: named('Dr. Chenn') }, 'Dr. Chenn of Globex'],
                 [mention, context]
    assert_equal([alice.id, cheng.id], candidates.map { it[:id] })
    assert_equal [named('Alice Chenn'), named('Dr. Chenn')], cheng.aliases
  end

  def test_auto_resolution_creates_a_new_entity_when_the_disambiguator_is_unsure
    candidates = [entity('Alice Chen'), entity('Alice Cheng')]
    use_resolution(:auto, threshold: 0.6)
    asked = disambiguate { 'NONE' }

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    assert_equal 1, asked.size
    refute_includes candidates.map(&:id), resolved.id
    assert_equal named('Alice Chenn'), resolved.name
  end

  def test_auto_resolution_creates_a_new_entity_when_the_disambiguator_fails
    candidates = [entity('Alice Chen'), entity('Alice Cheng')]
    use_resolution(:auto, threshold: 0.6)
    HTM.configure do |config|
      config.entity_disambiguator = ->(*) { raise 'connection refused' }
      config.logger = Logger.new(IO::NULL)
    end

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    refute_includes candidates.map(&:id), resolved.id
  ensure
    HTM::EntityDisambiguator.reset_circuit_breaker!
  end

  def test_auto_resolution_ignores_an_answer_that_is_not_a_candidate
    candidates = [entity('Alice Chen'), entity('Alice Cheng')]
    other = entity('Bob Ruiz')
    use_resolution(:auto, threshold: 0.6)
    disambiguate { other.id }

    resolved = HTM::EntityResolver.resolve(name: named('Alice Chenn'), type: :person)

    refute_includes [*candidates, other].map(&:id), resolved.id
  end

  def test_linking_a_node_gives_its_content_to_the_disambiguator
    alice = entity('Alice Chen')
    entity('Alice Cheng')
    use_resolution(:auto, threshold: 0.6)
    asked  = disambiguate { alice.id }
    memory = node('Alice Chenn signed for Globex')

    linked = HTM::EntityResolver.link(memory, name: named('Alice Chenn'), type: :person, surface_text: 'Alice Chenn')
    HTM::EntityResolver.link_mentions(memory, [{ text: 'Globex', type: 'person', canonical_name: named('Alice Chenm') }])

    assert_equal alice.id, linked.entity_id
    assert_equal([memory.content, memory.content], asked.map { it[1] })
    assert_equal [alice.id], memory.entities.map(&:id)
  end

  def test_a_given_context_wins_over_the_nodes_content
    resolver = HTM::EntityResolver.new(name: named('Alice Chen'), type: :person, context: 'the meeting notes')

    resolver.link_to(node('Alice Chen spoke'))

    assert_equal 'the meeting notes', resolver.context
  end

  def test_fuzzy_candidates_match_aliases_and_resolve_merged_entities
    alice = entity('Alice Chen')
    old = entity('Alyce Chenn')
    old.merge_into!(alice)
    globex = entity('Globex')
    globex.add_alias(named('Alice Chenn'))
    entity('Alice Chenn', type: 'organization')

    found = HTM::EntityResolver.new(name: named('Alice Chenn'), type: :person).fuzzy_candidates(min_similarity: 0.6)

    assert_equal [alice.id, globex.id].sort, found.map(&:id)
  end

  def test_fuzzy_match_needs_a_fuzzy_mode
    alice = entity('Alice Chen')
    resolver = HTM::EntityResolver.new(name: alice.name, type: :person)

    assert_nil resolver.fuzzy_match(mode: :exact)
    assert_equal alice.id, resolver.fuzzy_match(mode: :fuzzy).id
  end

  # link

  def test_link_records_a_mention_with_offsets
    memory = node('Yesterday Dr. Chen moved to Berlin')

    linked = HTM::EntityResolver.link(memory, name: named('Alice Chen'), type: :person, surface_text: 'Dr. Chen',
                                              confidence: 0.8, role: 'subject')

    assert_equal ['Dr. Chen', 'subject', 10, 18], linked.values.values_at(:surface_text, :role, :start_offset, :end_offset)
    assert_in_delta 0.8, linked.confidence
    assert_equal [named('Alice Chen')], memory.entities.map(&:name)
  end

  def test_link_is_idempotent_and_accepts_a_node_id
    memory = node('Globex signed')

    first = HTM::EntityResolver.link(memory, name: named('Globex'), type: :organization, surface_text: 'Globex')
    second = HTM::EntityResolver.link(memory.id, name: named('Globex'), type: :organization, surface_text: 'Globex')

    assert_equal first.id, second.id
    assert_equal 1, HTM::Models::NodeEntity.where(node_id: memory.id).count
  end

  def test_link_defaults_the_surface_text_to_the_name
    memory = node('Kickoff')

    linked = HTM::EntityResolver.link(memory, name: named('Globex'), type: :organization)

    assert_equal named('Globex'), linked.surface_text
    assert_nil linked.start_offset
  end

  def test_link_raises_for_a_missing_node
    assert_raises(HTM::NotFoundError) { HTM::EntityResolver.link(-1, name: named('Globex'), type: :organization) }
  end

  def test_link_mentions_links_every_mention
    memory = node('Dr. Chen joined Globex')
    mentions = [
      { text: 'Dr. Chen', type: 'person', canonical_name: named('Alice Chen'), confidence: 0.9, start_offset: 0, end_offset: 8 },
      { text: 'Globex', type: 'organization', canonical_name: named('Globex'), confidence: nil, start_offset: nil, end_offset: nil }
    ]

    linked = HTM::EntityResolver.link_mentions(memory, mentions)

    assert_equal([[0, 8], [16, 22]], linked.map { [it.start_offset, it.end_offset] })
    assert_equal [named('Alice Chen'), named('Globex')], memory.entities.map(&:name)
  end

  # names PostgreSQL and Ruby lower-case differently

  def test_resolve_finds_again_a_name_ruby_and_postgresql_lowercase_differently
    ['İstanbul', 'ǅ Bar', 'STRASSE ẞ'].each do |name|
      first = HTM::EntityResolver.resolve(name: named(name), type: :location, surface_text: named("#{name} İl"))
      again = HTM::EntityResolver.resolve(name: named(name), type: :location, surface_text: named("#{name} İl"))

      assert_equal first.id, again.id, name
      assert_equal first.id, HTM::EntityResolver.resolve(name: named("#{name} İl"), type: :location).id, "#{name} by alias"
      assert_equal [named("#{name} İl")], first.aliases
    end
  end

  def test_create_uses_the_entity_another_process_created_first
    istanbul = entity('İstanbul', type: 'location')
    resolver = HTM::EntityResolver.new(name: istanbul.name, type: :location)

    found = resolver.stub(:matched, nil) { resolver.entity }

    assert_equal istanbul.id, found.id
  end

  # mentions of a merged entity stay its own

  def test_a_mention_under_the_name_of_a_merged_entity_is_written_against_it
    corp, corporation = merged_pair
    memory = node('Zed Corporation shipped')

    linked = HTM::EntityResolver.link_mentions(memory, [{ text: corporation.name, type: 'organization', canonical_name: corporation.name }])

    assert_equal [corporation.id], linked.map(&:entity_id)
    assert_equal [corp.id], memory.entities.map(&:id)
    assert_equal corp.id, HTM::EntityResolver.resolve(name: corporation.name, type: :organization).id
  end

  def test_a_surface_text_naming_a_merged_entity_is_written_against_it
    corp, corporation = merged_pair
    memory = node('Zed Corporation shipped')

    linked = HTM::EntityResolver.link(memory, name: corp.name, type: :organization, surface_text: corporation.name)

    assert_equal corporation.id, linked.entity_id
    assert_empty corp.aliases
  end

  def test_a_new_alias_of_a_merged_entity_is_recorded_on_it
    corp, corporation = merged_pair

    HTM::EntityResolver.resolve(name: corporation.name, type: :organization, surface_text: named('ZedCo'))

    assert_equal [named('ZedCo')], corporation.aliases
    assert_empty corp.aliases
  end

  def test_unmerge_returns_everything_written_while_merged
    corp, corporation = merged_pair
    memory = node('Zed Corporation shipped')
    HTM::EntityResolver.link_mentions(memory, [{ text: corporation.name, type: 'organization', canonical_name: corp.name }])

    corporation.refresh.unmerge!

    assert_empty corp.nodes.all
    assert_empty corp.aliases
    assert_equal [memory.id], corporation.nodes.select_map(HTM::Models::Node::ID)
  end

  def test_an_alias_is_never_the_name_of_another_entity
    corp = entity('Zed Corp', type: 'organization')
    other = entity('Zed Corporation', type: 'organization')

    resolved = HTM::EntityResolver.resolve(name: corp.name, type: :organization, surface_text: other.name)

    assert_equal corp.id, resolved.id
    assert_empty corp.aliases
  end

  def test_an_overlong_surface_text_is_refused_with_an_entity_error
    error = assert_raises(HTM::EntityError) do
      HTM::EntityResolver.new(name: named('Alice Chen'), type: :person, surface_text: 'x' * (HTM.config.entity_max_name_length + 1))
    end

    assert_match(/longer than/, error.message)
  end

  private

  # Stubs the configured disambiguator with the block; returns the list
  # its calls' arguments are collected in
  def disambiguate(&answer)
    asked = []
    HTM.configure { |config| config.entity_disambiguator = ->(*arguments) { (asked << arguments) && answer.call } }
    asked
  end

  # "Zed Corp" with "Zed Corporation" merged into it
  def merged_pair
    corp = entity('Zed Corp', type: 'organization')
    corporation = entity('Zed Corporation', type: 'organization')
    corporation.merge_into!(corp)
    [corp, corporation]
  end

  def use_resolution(mode, threshold:)
    HTM.configure do |config|
      config.entity.resolution = mode
      config.entity.fuzzy_threshold = threshold
    end
  end
end
