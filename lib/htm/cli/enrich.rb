# frozen_string_literal: true

# HTM enrichment tasks: htm enrich SUBCOMMAND
#
# Catch up on, inspect and redo what HTM's background jobs add to each node:
# embeddings, tags and propositions.
#
#   htm enrich stats
#   htm enrich process_all

require_relative "group"

class HTM
  class CLI < Thor
    # The enrichment commands (htm enrich SUBCOMMAND): embeddings, tags and propositions
    class Enrich < Thor
      include Group

      desc "stats", "Show embedding and tag coverage of the nodes"
      def stats = htm_task { it::EnrichCommands.stats }

      desc "process_embeddings", "Generate embeddings for nodes that have none"
      def process_embeddings = htm_task { it::EnrichCommands.process_embeddings }

      desc "process_tags", "Extract tags for nodes that have none"
      def process_tags = htm_task { it::EnrichCommands.process_tags }

      desc "process_propositions", "Extract propositions from nodes not yet processed"
      def process_propositions = htm_task { it::EnrichCommands.process_propositions }

      desc "process_all", "Process all pending embeddings, tags and propositions"
      def process_all = htm_task { it::EnrichCommands.process_all }

      desc "reprocess_embeddings", "Regenerate the embedding of every node (asks first)"
      def reprocess_embeddings = htm_task { it::EnrichCommands.reprocess_embeddings }

      desc "failed", "Show nodes over an hour old still without an embedding or tags"
      def failed = htm_task { it::EnrichCommands.failed }

      desc "clear_all", "Clear every embedding and tag, for testing (asks first)"
      def clear_all = htm_task { it::EnrichCommands.clear_all }
    end
  end
end
