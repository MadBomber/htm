# frozen_string_literal: true

require_relative "lexical_embedding"

class HTM
  module Bench
    # Stand-ins for HTM's LLM enrichment that need no model, so a run is the
    # same every time. Each is given to HTM.configure in place of the LLM
    # callable and goes through the same services and jobs as the real one.
    # They read lists that come with the corpus; they do not understand text.
    module Deterministic
      # Tags from a keyword list: a text gets a tag when it has one of the
      # tag's keywords (every word of a keyword of several words). Words
      # are compared as LexicalEmbedding.terms gives them.
      class TagLexicon
        # @param taxonomy [Hash{String => Array<String>}] tag => keywords
        def initialize(taxonomy)
          @keywords = taxonomy.transform_values { |words| words.map { LexicalEmbedding.terms(it) }.reject(&:empty?) }
        end

        # @param text [String]
        # @param _ontology [Array<String>] existing tags; not used
        # @return [Array<String>] the tags whose keywords the text has
        def call(text, _ontology = [])
          terms = LexicalEmbedding.terms(text)
          @keywords.filter_map { |tag, keywords| tag if keywords.any? { (it - terms).empty? } }
        end

        # @param texts [Array<String>]
        # @return [Array<Array<String>>] the tags of each text
        def batch(texts, _ontology = []) = texts.map { call(it) }
      end

      # Entity mentions from a name list: an entity is mentioned when the
      # text has its name or one of its aliases as whole words
      class Gazetteer
        # @param entities [Array<Hash>] { "name", "type", "aliases" }
        def initialize(entities)
          @entities = entities.map do |entity|
            names = [entity.fetch("name"), *entity["aliases"]].sort_by { -it.size }
            { name: entity.fetch("name"), type: entity.fetch("type"), pattern: /\b(?:#{names.map { Regexp.escape(it) }.join('|')})\b/i }
          end
        end

        # @param text [String]
        # @param _existing [Hash] known entity names; not used
        # @return [Array<Hash>] one mention per entity found: "text" (as the
        #   content has it), "name", "type", "confidence"
        def call(text, _existing = {})
          @entities.filter_map do |entity|
            surface = text[entity[:pattern]]
            { "text" => surface, "name" => entity[:name], "type" => entity[:type], "confidence" => 1.0 } if surface
          end
        end
      end

      # Propositions as sentences: a text of two or more sentences gives one
      # proposition per sentence, a shorter one gives none. A sentence is not
      # an atomic, self-contained fact; this only puts proposition nodes in
      # memory so the rest of the pipeline can be measured with them.
      module SentenceSplitter
        # Sentences shorter than this say too little to stand alone
        MIN_LENGTH = 20

        # @param text [String]
        # @return [Array<String>]
        def self.call(text)
          sentences = text.to_s.split(/(?<=[.!?])\s+/).map(&:strip).select { it.size >= MIN_LENGTH }
          sentences.size > 1 ? sentences : []
        end
      end
    end
  end
end
