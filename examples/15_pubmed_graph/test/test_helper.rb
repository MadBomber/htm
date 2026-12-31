# frozen_string_literal: true

# Loads the Atlas's code without connecting to a database. A test that needs
# one says so with Atlas::TestRows or skips.

ENV['BUNDLE_GEMFILE'] = File.expand_path('../Gemfile', __dir__)
ENV['ATLAS_ENV'] = 'test'
ENV['RACK_ENV'] = 'test'
ENV['HTM_SERVICE__NAME'] ||= 'htmatlas' # a copy of the database; no test goes to htm_pubmed
require_relative '../boot'
require_relative '../lib/atlas'
require 'minitest/autorun'
require 'rack/test'

# A small world: two articles, three propositions, three entities (one merged away), three tags
module AtlasTestRows
  module_function

  def article(id, title, occurred_at: Time.new(2024, 3, id), **metadata)
    { id:, content: "#{title}\n\nAbstract of #{title}.", occurred_at:,
      metadata: { 'source' => 'pubmed', 'title' => title, 'pmid' => id.to_s, 'journal' => 'Blood', 'authors' => ['Ann Lee', 'Bo Chen'] }
        .merge(metadata.transform_keys(&:to_s)) }
  end

  def proposition(id, text) = { id:, content: text, metadata: {}, occurred_at: nil }

  def rows(**changes)
    {
      memories: [article(1, 'Trisomy and leukemia'), article(2, 'Trisomy and exercise', occurred_at: Time.new(2020, 1, 2)),
                 proposition(11, 'Cytarabine treats leukemia.'), proposition(12, 'GATA1 variants cause leukemia.'),
                 proposition(21, 'Exercise improves strength.')],
      entities: [{ id: 1, name: 'leukemia', entity_type: 'disease', merged_into_id: nil },
                 { id: 2, name: 'cytarabine', entity_type: 'chemical', merged_into_id: nil },
                 { id: 3, name: 'GATA1', entity_type: 'gene', merged_into_id: nil },
                 { id: 4, name: 'leukaemia', entity_type: 'disease', merged_into_id: 1 }],
      aliases: [{ entity_id: 1, alias: 'blood cancer' }],
      tags: [{ id: 1, name: 'diseases:neoplasms:leukemia', vocabulary_term_id: 9 }, { id: 2, name: 'health:exercise', vocabulary_term_id: nil },
             { id: 3, name: 'diseases:down-syndrome', vocabulary_term_id: 8 }],
      robots: [{ id: 1, name: 'Reader' }],
      links: [{ from_node_id: 11, to_node_id: 1 }, { from_node_id: 12, to_node_id: 1 }, { from_node_id: 21, to_node_id: 2 }],
      mentions: [{ node_id: 1, entity_id: 1 }, { node_id: 11, entity_id: 2 }, { node_id: 11, entity_id: 4 }, { node_id: 12, entity_id: 3 },
                 { node_id: 12, entity_id: 1 }],
      taggings: [{ node_id: 1, tag_id: 1 }, { node_id: 1, tag_id: 3 }, { node_id: 2, tag_id: 3 }, { node_id: 2, tag_id: 2 }, { node_id: 21, tag_id: 2 }],
      relationships: [{ source_id: 1, target_id: 2, origin: 'embedding_similarity', weight: 0.8 }],
      robot_nodes: [{ robot_id: 1, node_id: 1 }]
    }.merge(changes)
  end

  # @return [Atlas::Dataset]
  def dataset(**) = Atlas::Dataset.new(rows(**))
end
