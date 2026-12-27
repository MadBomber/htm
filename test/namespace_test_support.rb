# frozen_string_literal: true

require 'test_helper'
require 'securerandom'

# Two namespaces that hold the same text, tags, entities, links and file,
# and each one memory of its own. Whatever is asked in one must answer with
# its own rows and never with the other's.
#
# The vectors are near-identical and every test deletes its rows, so searches
# compare every row: the index can miss new ones until the next vacuum.
module NamespaceTestSupport
  include ExactNeighbors

  SHARED = 'Alice Chen runs PostgreSQL at Globex'
  TOPIC  = 'PostgreSQL'

  # Keys whose values are node ids
  NODE_IDS = %w[node_id node_ids evidence conflicts source_node_ids].freeze

  # One namespace and what it holds
  World = Data.define(:htm, :common, :older, :own, :person, :company, :secret) do
    def name = htm.namespace
    def ids = [common, older, own].map(&:id)
    def entity_ids = [person, company].map(&:id)
  end

  def setup
    skip_without_database
    configure_htm_with_mocks(dimensions: 8)
    HTM.config.embedding_generator = ->(text) { NamespaceTestSupport.vector(text) }
    HTM.config.tag_extractor = ->(_text, _ontology) { ['database:postgresql'] }
    HTM::LongTermMemory::TagOperations.popular_tag_names.clear
    @run   = SecureRandom.hex(4)
    @acme  = world("acme-#{@run}", 'heron')
    @beta  = world("beta-#{@run}", 'osprey')
  end

  def teardown
    return unless database_available? && @run

    names = [@acme, @beta].compact.map(&:name)
    NamespaceTestSupport.erase(names)
    reset_htm_configuration
    HTM::LongTermMemory::TagOperations.popular_tag_names.clear
  end

  # Near-identical vectors, so every node is a neighbor of every other
  def self.vector(text) = Array.new(8) { |place| 1.0 + ((text.sum + place) % 5 * 0.01) }

  def self.erase(names)
    db = HTM.db
    nodes = db[:nodes].where(namespace: names).select(:id)
    db[:node_links].where(from_node_id: nodes).delete
    db[:node_links].where(to_node_id: nodes).delete
    %i[recall_logs nodes entities tags file_sources robots].each { db[it].where(namespace: names).delete }
  end

  private

  def world(name, secret)
    htm    = HTM.new(robot_name: 'shared-name', namespace: name, session: 'talk-1')
    people = [{ name: 'Alice Chen', type: :person }, { name: 'Globex', type: :organization }]
    older  = remembered(htm, 'Alice Chen ran PostgreSQL at Initech', entities: people.first(1))
    common = remembered(htm, SHARED, entities: people, supersedes: older, reason: "moved, says #{secret}")
    own    = remembered(htm, "PostgreSQL password of the #{secret}", entities: people)
    htm.profile_add('Alice Chen', kind: :attribute, content: "Prefers the #{secret}", sources: [own])
    HTM.with_namespace(name) do
      World.new(htm:, secret:, **{ common:, older:, own: }.transform_values { HTM::Models::Node.with_deleted[it] },
                person: HTM::EntityLookup.find!('Alice Chen'), company: HTM::EntityLookup.find!('Globex'))
    end
  end

  def remembered(htm, text, **) = htm.remember(text, tags: ['database:postgresql'], **)

  def logged
    lines  = []
    logger = Logger.new(StringIO.new)
    logger.formatter = ->(_severity, _time, _program, message) { (lines << message.sub(/\A\([\d.]+s\) /, '')).then { '' } }
    HTM.db.loggers << logger
    yield
    lines
  ensure
    HTM.db.loggers.delete(logger)
  end

  def in_acme(&) = HTM.with_namespace(@acme.name, &)

  # @param answer [Object] what a read in acme returned
  def assert_only_acme(answer, message = nil)
    text = answer.inspect

    refute_includes text, @beta.secret, message
    refute_includes text, @beta.name, message
    found = ids_in(answer)
    assert_empty found & @beta.ids, "#{message}: nodes of the other namespace"
    answer
  end

  # Node ids anywhere in an answer: models, node hashes and lists of node ids
  def ids_in(answer)
    case answer
    when HTM::Models::Node then [answer.id]
    when Array then answer.flat_map { ids_in(it) }
    when Hash
      own = answer.values_at('id', :id).compact if answer.keys.map(&:to_s).include?('content') && !answer.key?(:kind)
      [*own, *answer.flat_map { |key, value| NODE_IDS.include?(key.to_s) ? Array(value) : ids_in(value) }]
    else []
    end
  end
end
