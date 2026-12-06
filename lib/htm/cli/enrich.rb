# frozen_string_literal: true

# HTM enrichment tasks: htm enrich SUBCOMMAND
#
# Catch up on, inspect and redo what HTM's background jobs add to each node:
# embeddings, tags, entities and propositions.
#
#   htm enrich stats
#   htm enrich process_all

require_relative "group"

class HTM
  class CLI < Thor
    # The enrichment commands (htm enrich SUBCOMMAND): embeddings, tags, entities and propositions
    class Enrich < Thor
      include Group

      desc "stats", "Show embedding, tag and entity coverage of the nodes"
      def stats = htm_task { it::EnrichCommands.stats }

      desc "process_embeddings", "Generate embeddings for nodes that have none"
      def process_embeddings = enrich(:process_embeddings)

      desc "process_tags", "Extract tags for nodes that have none"
      def process_tags = enrich(:process_tags)

      desc "process_entities", "Extract entities for nodes that mention none and were never examined (also while entity.enabled is off)"
      def process_entities = enrich(:process_entities)

      desc "process_propositions", "Extract propositions from nodes not yet processed"
      def process_propositions = enrich(:process_propositions)

      desc "process_all", "Process all pending embeddings, tags, entities (when entity.enabled) and propositions"
      def process_all = enrich(:process_all)

      desc "reprocess_embeddings", "Regenerate the embedding of every node (asks first)"
      def reprocess_embeddings = enrich(:reprocess_embeddings)

      desc "failed", "Show nodes over an hour old still without an embedding or tags"
      def failed = htm_task { it::EnrichCommands.failed }

      desc "clear_all", "Clear every embedding and tag, for testing (asks first)"
      def clear_all = htm_task { it::EnrichCommands.clear_all }

      private

      # Run the named enrichment command; exit 1 when it processed no node and failed on at least one
      def enrich(name) = htm_task { it::EnrichCommands.checked(name) }
    end
  end
end
