# frozen_string_literal: true

require_relative '../test_helper'
require 'active_job'
require 'tmpdir'

# A domain per namespace: where the profiles of a namespace come from, and
# that everything done for a memory uses those of its own namespace
class NamespaceDomainTest < Minitest::Test
  MESH = File.expand_path('../fixtures/standards/mesh_desc2026_cut.xml', __dir__)
  TEXT = 'Alice Chen studies trisomy 21.'
  FIELD = <<~YAML
    name: field
    entity_types:
      - name: disease
        description: A disease or syndrome
    tag_vocabulary: mesh_test
    authorities: [{ name: mesh_test, case_sensitive: false }]
    frontmatter: { mesh: { tags: mesh_test } }
    annotator: pubtator
  YAML

  def setup
    skip_without_database
    configure_htm_with_mocks
    @run     = SecureRandom.hex(4)
    @field   = "field-#{@run}"
    @plain   = "plain-#{@run}"
    @dir     = Dir.mktmpdir
    File.write("#{@dir}/field.yml", FIELD)
    HTM.config.domain.path = @dir
  end

  def teardown
    return unless @dir

    HTM::Vocabulary.remove('mesh_test')
    HTM::Authority.remove('mesh_test')
    HTM.db[:namespace_domains].where(Sequel.like(:namespace, "%#{@run}")).delete
    %i[nodes entities tags robots].each { |table| HTM.db[table].where(namespace: [@field, @plain]).delete }
    FileUtils.remove_entry(@dir)
    HTM::Domain.reload!
    reset_htm_configuration
  end

  # where the profiles come from

  def test_a_namespace_without_a_domain_has_the_configured_one
    assert_equal ['general'], HTM::Domain.for(@plain).names
    assert_equal %w[person organization location product event], HTM.with_namespace(@plain) { HTM.config.entity_types }
    refute_includes HTM::Domain.assigned.keys, @plain
  end

  def test_an_assigned_domain_applies_in_its_namespace_only
    HTM::Domain.assign(@field, %w[field])

    assert_equal ['field'], HTM::Domain.for(@field).names
    assert_equal [['disease'], ['mesh_test']], HTM.with_namespace(@field) { [HTM.config.entity_types, HTM::TagVocabulary.names] }
    assert_equal [['general'], []], [HTM::Domain.active.names, HTM::TagVocabulary.names]
    assert_equal ['field'], HTM::Domain.assigned[@field]
  end

  def test_an_assignment_goes_before_the_configuration_and_can_be_taken_back
    HTM.config.domain.namespaces = { @field => 'field, general' }

    assert_equal %w[field general], HTM::Domain.for(@field).names
    HTM::Domain.assign(@field, 'general')

    assert_equal [['general']] * 2, [HTM::Domain.for(@field).names, HTM::Domain.assigned[@field]]
    HTM::Domain.unassign(@field)

    assert_equal [%w[field general]] * 2, [HTM::Domain.for(@field).names, HTM::Domain.assigned[@field]]
  end

  def test_assigning_again_replaces_the_profiles
    HTM::Domain.assign(@field, %w[field general])
    HTM::Domain.assign(@field, [:general, 'general'])

    assert_equal ['general'], HTM::Domain.assigned[@field]
  end

  def test_what_cannot_be_used_is_not_stored
    assert_raises(HTM::DomainError) { HTM::Domain.assign(@field, %w[field nonesuch]) }
    assert_raises(HTM::DomainError) { HTM::Domain.assign(@field, []) }
    assert_raises(HTM::ValidationError) { HTM::Domain.assign('not a name', %w[field]) }
    refute_includes HTM::Domain.assigned.keys, @field
  end

  def test_another_process_sees_the_assignment
    HTM::Domain.assign(@field, %w[biomedical])
    script = 'require "htm"; HTM.with_namespace(ARGV.first) { puts HTM.config.entity_types.first(2).join(",") }'

    assert_equal 'gene,disease', IO.popen([RbConfig.ruby, '-Ilib', '-e', script, @field], &:readlines).last.chomp # a log line may come first
  end

  # checks

  def test_a_mistake_in_the_configured_namespaces_is_reported_when_it_loads
    [{ @field => ['nonesuch'] }, 'field', ['field']].each do |namespaces|
      assert_raises(HTM::DomainError, namespaces.inspect) { HTM.configure { |config| config.domain.namespaces = namespaces } }
    end
    assert_raises(HTM::ValidationError) { HTM.configure { |config| config.domain.namespaces = { 'not a name' => ['field'] } } }
  end

  def test_a_tag_mode_needs_a_vocabulary_in_one_of_the_configured_domains
    HTM.config.tag.mode = :controlled
    assert_raises(StandardError) { HTM.config.validate_tag_mode }
    HTM.config.domain.namespaces = { @field => ['field'] }

    assert_nil HTM.config.validate_tag_mode
  end

  def test_a_stored_domain_that_is_gone_stops_its_own_namespace_only
    HTM::Domain.assign(@field, %w[field])
    File.delete("#{@dir}/field.yml")
    HTM::Domain.reload!

    assert_match(/Unknown domain profile "field"/, HTM::Domain.report_problems[@field])
    assert_raises(HTM::DomainError) { HTM.new(robot_name: 'gone', namespace: @field) }
    assert_equal @plain, HTM.new(robot_name: 'here', namespace: @plain).namespace
  end

  def test_texts_are_read_with_the_configured_domain_when_there_is_no_database
    HTM.stub(:db, -> { raise Sequel::DatabaseConnectionError, 'refused' }) do
      assert_equal ['general'], HTM::Domain.active.names
      assert_raises(Sequel::DatabaseConnectionError) { HTM::Domain.assign(@field, %w[field]) }
    end
  end

  # htm-cli calls it
  def test_the_deprecated_reader_answers_for_the_current_namespace
    HTM::Domain.assign(@field, %w[field])

    assert_equal ['general'], HTM.config.active_domain.names
    assert_equal ['field'], HTM.with_namespace(@field) { HTM.config.active_domain.names }
  end

  def test_the_configured_domain_is_used_until_the_table_is_there
    HTM.config.domain.namespaces = { @field => ['field'] }
    HTM.db.transaction(rollback: :always) do
      HTM.db.drop_table(:namespace_domains)
      HTM::Domain.reload!

      assert_equal @field, HTM.new(robot_name: 'early', namespace: @field).namespace
      assert_equal ['disease'], HTM.with_namespace(@field) { HTM.config.entity_types }
      assert_equal({ @field => ['field'] }, HTM::Domain.assigned)
    end
    assert_equal ['field'], HTM::Domain.for(@field).names
  end

  def test_the_mentions_of_a_text_share_one_look_up
    mentions = Array.new(6) { { 'text' => "Person #{it}", 'type' => 'person' } }
    known    = mentions.map { { name: "#{it['text']} #{@run}", type: :person } }
    HTM::Domain.for(@plain)
    htm = HTM.new(robot_name: 'counted', namespace: @plain)

    checking = look_ups { assert_equal 6, HTM::EntityService.validate_and_filter(mentions).size }
    one = look_ups { htm.remember("One of #{@run}", entities: known.first(1)) }
    six = look_ups { htm.remember("Six of #{@run}", entities: known) }

    assert_equal [1, one], [checking, six]
  end

  def test_a_call_chain_in_a_job_keeps_the_domain_of_the_job
    HTM::Jobs::NodeScope.enter(@field) do
      HTM::Domain.active
      HTM::Domain.assign(@field, %w[field])

      assert_equal(['general'], HTM::Domain::Assignments.keep { HTM::Domain.active.names })
    end
  end

  def test_a_new_domain_makes_cached_searches_stale
    cache = HTM::QueryCache.new
    count = 0
    ask   = -> { cache.fetch(:hybrid) { count += 1 } }
    2.times { ask.call }
    HTM::Domain.assign(@field, %w[field])
    2.times { ask.call }
    HTM::Domain.unassign(@field)
    ask.call

    assert_equal 3, count
  end

  def test_a_job_keeps_to_the_domain_it_began_with
    HTM::Jobs::NodeScope.enter(@field) do
      assert_equal ['general'], HTM::Domain.active.names
      HTM::Domain.assign(@field, %w[field])

      assert_equal ['general'], HTM::Domain.active.names
    end
    assert_equal ['field'], HTM::Domain.for(@field).names
  end

  # what is done for a memory

  def test_each_memory_is_tagged_and_read_with_the_domain_of_its_namespace
    read_with_models

    %i[inline thread fiber active_job].each do |backend|
      in_field, in_plain = [@field, @plain].map { |name| remembered(name, backend) }

      assert_equal [%w[disease], [@down], ['Down Syndrome']], in_field, backend
      assert_equal [%w[person], ['people:researchers'], ['Alice Chen']], in_plain, backend
    end
  end

  # Sidekiq, like any queue, hands the payload to the Runner in another process
  def test_a_queued_job_needs_no_namespace
    read_with_models
    HTM.config.entity.enabled = false
    id = HTM.new(robot_name: 'queued', namespace: @field).remember("#{TEXT} queued")
    HTM.config.entity.enabled = true
    Thread.new { HTM::Jobs::Runner.run('HTM::Jobs::GenerateEntitiesJob', { 'node_id' => id }) }.join

    assert_equal %w[disease], outcome(@field, id).first
  end

  def test_a_proposition_is_tagged_with_the_domain_of_its_source
    read_with_models
    HTM.config.entity.enabled = false
    HTM.config.proposition.enabled = true
    fact = "Trisomy 21 causes delay #{@run}."
    stub_extracted_propositions([fact]) { HTM.new(robot_name: 'facts', namespace: @field).remember("#{TEXT} facts") }

    HTM.with_namespace(@field) { assert_equal [@down], HTM::Models::Node.first(content: fact).tags.map(&:name) }
  end

  def test_annotators_and_headings_are_those_of_the_namespace
    HTM.config.entity.enabled = true
    HTM::DomainImport.run(:mesh, MESH, as: :vocabulary, name: 'mesh_test')
    HTM::Domain.assign(@field, %w[field])
    asked = ->(name) { HTM.with_namespace(name) { [HTM::DocumentAnnotations.enabled?, HTM::HeadingTags.headings({ 'mesh' => ['Down Syndrome'] }).size] } }

    assert_equal [[true, 1], [false, 0]], [asked.call(@field), asked.call(@plain)]
  end

  # changing it

  def test_assigning_tells_what_no_longer_fits
    read_with_models
    HTM.config.entity.enabled = true
    HTM.new(robot_name: 'drift', namespace: @field).remember(TEXT)

    refute_predicate HTM::Domain.drift(@field), :any?
    drift = HTM::Domain.assign(@field, %w[general])

    assert_equal({ tags: 1, entities: 1, types: { 'disease' => 1 } }, drift.to_h)
    assert_predicate drift, :any?
    refute_predicate HTM::Domain.assign(@field, %w[field]), :any?
  end

  # The recipe of docs/guides/domains.md
  def test_what_no_longer_fits_can_be_read_again
    read_with_models
    id = HTM.new(robot_name: 'again', namespace: @field).remember(TEXT)
    HTM::Domain.assign(@field, %w[general])
    HTM.with_namespace(@field) do
      assert_equal [[id], [id]], [outdated(:tags), outdated(:entities)]
      HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: id)
      tag_again
    end

    assert_equal [%w[person], ['people:researchers'], ['Alice Chen']], outcome(@field, id)
    assert_equal [0, 0], HTM::Domain.drift(@field).to_h.values_at(:tags, :entities)
  end

  def test_an_inherited_tag_counts_as_made_under_the_domain_of_its_source
    source, fact = tagged_source_and_proposition
    HTM::Domain.assign(@field, %w[general])
    HTM.with_namespace(@field) do
      HTM::EnrichmentStamp.clear(fact, :tags)
      HTM::TagPropagation.to_propositions(source)

      assert_equal [source, fact].sort, outdated(:tags)
    end
  end

  # The recipe of docs/guides/domains.md
  def test_inherited_tags_are_passed_on_again_without_asking_the_model
    source, fact = tagged_source_and_proposition
    HTM::Domain.assign(@field, %w[general])
    asked = []
    HTM.config.tag_extractor = ->(text, _names) { (asked << text) && ['people:researchers'] }
    HTM.with_namespace(@field) { tag_again }

    assert_equal ["#{TEXT} facts"], asked
    [source, fact].each { assert_equal ['people:researchers'], outcome(@field, it)[1] }
    assert_equal 0, HTM::Domain.drift(@field).tags
  end

  private

  def look_ups(&)
    lines  = []
    logger = Logger.new(StringIO.new, formatter: ->(_level, _time, _name, line) { (lines << line).then { '' } })
    HTM.db.loggers << logger
    yield
    lines.count { it.include?('FROM "namespace_domains"') }
  ensure
    HTM.db.loggers.delete(logger)
  end

  def outdated(kind) = HTM::Models::Node.where(HTM::EnrichmentStamp.under_other_domain(kind)).select_order_map(:id)

  # As the guide does it, in the current namespace
  def tag_again
    ids       = outdated(:tags)
    inherit   = HTM.config.proposition_tag_mode == :inherit
    inherited = inherit ? HTM::Models::Node.extracted_propositions.where(id: ids).select_map(:id) : []
    (ids - inherited).each do |id|
      HTM::Models::NodeTag.for_node(id).delete
      HTM::Jobs::GenerateTagsJob.perform(node_id: id)
    end
    HTM.db.transaction do
      HTM::Models::NodeTag.where(node_id: inherited).delete
      inherited.each { |id| HTM::EnrichmentStamp.clear(id, :tags) }
      sources = HTM::Models::NodeLink.proposition_ids.where(from_node_id: inherited)
      sources.distinct.select_map(:to_node_id).each { |id| HTM::TagPropagation.to_propositions(id) }
    end
  end

  # @return [Array(Integer, Integer)] ids of a memory tagged under the field domain and of its proposition
  def tagged_source_and_proposition
    read_with_models
    HTM.config.entity.enabled = false
    HTM.config.proposition.enabled = true
    HTM.config.proposition.tag_mode = :inherit
    text   = "Trisomy 21 causes delay #{@run}."
    source = stub_extracted_propositions([text]) { HTM.new(robot_name: 'facts', namespace: @field).remember("#{TEXT} facts") }
    [source, HTM.with_namespace(@field) { HTM::Models::Node.first(content: text).id }]
  end

  # The field namespace takes tags from MeSH, the plain one makes them up. The
  # entity model answers for both; what is kept depends on the domain.
  def read_with_models
    HTM::DomainImport.run(:mesh, MESH, as: :vocabulary, name: 'mesh_test')
    HTM::DomainImport.run(:mesh, MESH, as: :authority, name: 'mesh_test')
    HTM::Domain.assign(@field, %w[field])
    @down = HTM::Models::VocabularyTerm.of('mesh_test').titled('Down Syndrome').path
    HTM.config.tag.mode = :controlled
    HTM.config.entity.enabled = true
    HTM.config.tag_extractor = ->(_text, names) { names.is_a?(HTM::Domain::TermNames) ? [@down] : ['people:researchers'] }
    HTM.config.entity_extractor = lambda { |_text, _known|
      [{ text: 'Alice Chen', type: 'person', canonical_name: 'Alice Chen' }, { text: 'trisomy 21', type: 'disease', canonical_name: 'trisomy 21' }].to_json
    }
  end

  # @return [Array] the entity types, tags and entity names of a new memory
  def remembered(namespace, backend)
    HTM.config.job.backend = backend
    ActiveJob::Base.queue_adapter = :inline
    before = Thread.list
    id = HTM.new(robot_name: 'reader', namespace:).remember("#{TEXT} #{backend}")
    (Thread.list - before).each { it.join(5) }
    outcome(namespace, id)
  end

  def outcome(namespace, id)
    HTM.with_namespace(namespace) do
      node = HTM::Models::Node[id]
      [node.entities.map(&:entity_type), node.tags.map(&:name), node.entities.map(&:name)]
    end
  end
end
