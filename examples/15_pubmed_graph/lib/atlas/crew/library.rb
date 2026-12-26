# frozen_string_literal: true

require_relative 'evidence'
require_relative 'mentions'

module Atlas
  module Crew
    # What the librarians look things up in: HTM's searches and entities, the
    # counts of the dataset, and the answers that were kept. Everything comes
    # back as Evidence.
    class Library
      ROBOT = 'Atlas Librarian'
      # nomic-embed-text gives unrelated text about 0.56 and related text 0.68
      # and more. Below this, only a good match of the words counts.
      CLOSE = 0.62
      WORDS = 0.3

      # Hybrid search asks a model for the tags of every question, which takes
      # four to seven seconds here. The tags whose names are in the question do
      # as well, at once. Goes on one HTM instance's long-term memory.
      module NamedTags
        attr_accessor :tag_names

        def query_tag_matches(query)
          words = Text.words(query)
          names = tag_names.to_a.select { |_, label| label.any? && (label - words).empty? }.map(&:first)
          { extracted: [], matched: names }
        end
      end

      def initialize(data, kept: Kept.new)
        @data     = data
        @kept     = kept
        @mentions = Mentions.new(data)
      end

      attr_reader :mentions

      # Else an error message would have the whole dataset in it
      def inspect = "#<#{self.class}>"

      # HTM's hybrid search, without what is only the least unrelated
      #
      # @return [Array<Evidence>] articles and propositions, the best first
      def search(query, limit: 10) = evidence(recall(query, strategy: :hybrid, limit:).select { related?(it) })

      # Needs no model at all
      def search_words(query, limit: 12) = evidence(recall(query, strategy: :fulltext, limit:))

      # What HTM knows about an entity, with memories that mention it
      #
      # @param name [String] a name or an alias
      # @param about [String] the question, which decides what memories are taken
      # @return [Hash, nil] entity:, aliases:, articles:, related: names, evidence:; nil for a name nobody mentions
      def entity(name, about:, limit: 5)
        entity  = @mentions.entity(name) or return
        facts   = entity.proposition_ids.map { @data.proposition(it) }.max_by(limit) { [Text.shared(it.text, about), it.id] }
        related = Memory.with(ROBOT) { |htm| htm.related_entities(entity.id, limit: 8) }.map { it[:name] }
        { entity:, aliases: entity.aliases, articles: entity.article_ids.size, related:, evidence: facts.filter_map { Evidence.of(it.id, @data) } }
      end

      # The entities of one type in the articles about something, each with the memory that says most about it
      #
      # @param limit [Integer] how many get their memory
      # @return [Array<Hash>] all of them: entity:, articles: Integer, evidence: Evidence or nil
      def entities(about:, type:, limit: 12)
        @mentions.entities(about, type:).each_with_index.map do |found, rank|
          fact = @mentions.fact(found[:entity], about, found[:article_ids]) if rank < limit
          { entity: found[:entity], articles: found[:article_ids].size, evidence: (Evidence.of(fact&.id || found[:article_ids].first, @data) if rank < limit) }
        end
      end

      # @param ids [Array<Integer>]
      # @return [Array<Evidence>] those memories that are still there
      def memories(ids) = ids.filter_map { Evidence.of(it, @data) }

      # Answers that were kept and have to do with a question
      #
      # @return [Array<Earlier>]
      def kept(question) = @kept.recall(question)

      private

      def recall(query, **)
        Memory.with(ROBOT) do |htm|
          Library.name_tags(htm, @data)
          htm.recall(query, raw: true, **)
        end
      end

      # @param htm [HTM]
      def self.name_tags(htm, data)
        store = htm.long_term_memory
        store.extend(NamedTags) unless store.is_a?(NamedTags)
        store.tag_names = data ? data.tags.map { [it.name, Text.words(it.label)] } : []
      end

      def related?(row) = row['similarity'].to_f >= CLOSE || row['text_rank'].to_f >= WORDS
      def evidence(rows) = rows.filter_map { Evidence.of(it['id'], @data, status: it['epistemic_status']) }
    end
  end
end
