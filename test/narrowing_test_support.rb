# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'namespace_test_support'

# A small library of memories in a namespace of its own, to narrow by tag,
# metadata, entity and time. No model may read a query: the tag extractor and
# the embedding generator raise unless a test replaces them.
module NarrowingTestSupport
  ModelAsked = Class.new(StandardError)

  # name => [text, options of #remember]
  LIBRARY = {
    dementia: ['Amyloid plaques in dementia',
               { tags: %w[mesh:diseases:dementia topic:brain], occurred_at: '2024-03-01',
                 metadata: { journal: 'Cell Rep', kind: 'review', year: 2024, authors: %w[Chen Okafor] },
                 entities: [{ name: 'Alice Chen', type: :person }, { name: 'Globex', type: :organization }] }],
    diabetes: ['Amyloid deposits in diabetes',
               { tags: %w[mesh:diseases:diabetes mesh:chemicals], occurred_at: '2025-06-01',
                 metadata: { journal: 'Pediatrics', kind: 'trial', year: 2025, authors: %w[Chen] },
                 entities: [{ name: 'Alice Chen', type: :person }] }],
    diseases: ['Registry of diseases',
               { tags: %w[mesh:diseases], occurred_at: '2025-07-01',
                 metadata: { journal: 'Blood', kind: 'review', open: true, details: { pages: 3 } } }],
    insulin: ['Insulin and amyloid chemistry',
              { tags: %w[mesh:chemicals:insulin], occurred_at: '2023-12-20', occurred_until: '2024-01-10',
                metadata: { kind: 'review' }, entities: [{ name: 'Globex', type: :organization }] }],
    bare: ['A note about nothing', { occurred_at: '2022-05-05' }]
  }.freeze

  def setup
    skip_without_database
    configure_htm_with_mocks(dimensions: 8)
    refuse_models
    @namespace = "narrow-#{SecureRandom.hex(4)}"
    @htm = HTM.new(robot_name: 'narrower', namespace: @namespace)
    @ids = stored(LIBRARY)
    refuse_models
  end

  def teardown
    return unless database_available? && @namespace

    NamespaceTestSupport.erase([@namespace, "#{@namespace}-other"])
    reset_htm_configuration
  end

  # Amyloid texts point one way, all others another
  def self.vector(text) = text.match?(/amyloid/i) ? [1.0, 0.1, *([0.0] * 6)] : [0.0, 0.1, 1.0, *([0.0] * 5)]

  private

  def stored(library)
    HTM.config.tag_extractor = ->(_text, _ontology) { [] }
    HTM.config.embedding_generator = ->(text) { NarrowingTestSupport.vector(text) }
    library.transform_values { |(text, options)| @htm.remember(text, **options) }
  end

  def refuse_models
    HTM.config.tag_extractor = ->(*) { raise ModelAsked, 'tag model' }
    HTM.config.embedding_generator = ->(*) { raise ModelAsked, 'embedding model' }
  end

  def embed_queries = HTM.config.embedding_generator = ->(text) { NarrowingTestSupport.vector(text) }

  # Names of the library's memories a recall returned, in its order
  def names(rows) = rows.map { @ids.key(it['id']) }

  def recalled(topic, **) = names(@htm.recall(topic, raw: true, observe: false, **))

  # Names, in no order
  def matched(topic = nil, **) = @htm.facets(topic, ids: true, **)[:ids].map { @ids.key(it) }.sort
end
