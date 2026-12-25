# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Hybrid search's relationship source (relationships.recall_enabled):
    # the memories tied to the ones the vector search found
    #
    # The seeds are the best vector candidates at or above seed_min_similarity,
    # so the walk costs no second vector search and has nothing to start from
    # without a query embedding. From each seed it follows the
    # node_relationships edges one hop, in both directions, to at most
    # max_neighbors active nodes that pass the recall's filters, the heaviest
    # edges first. A node's weight is the sum of the edges that reach it, so a
    # node tied to several seeds ranks above a node tied to one.
    #
    # An edge stored in both directions, or under several types, counts once
    # per seed, at its highest weight. The sum is numeric, not floating
    # point: it does not depend on the order the edges are read in.
    #
    # Everything here builds SQL for the one hybrid search statement; nothing
    # runs a query of its own.
    #
    # @!attribute seed_limit [Integer] vector candidates the walk starts from
    # @!attribute min_similarity [Float] cosine similarity to the query a seed needs
    # @!attribute max_neighbors [Integer] neighbors followed from each seed
    #
    RelationshipWalk = Data.define(:seed_limit, :min_similarity, :max_neighbors) do
      # @param config [HTM::Config]
      # @return [RelationshipWalk, nil] the configured walk; nil when relationships.recall_enabled is off
      def self.configured(config = HTM.config)
        return unless config.relationship_recall_enabled

        new(seed_limit: config.relationship_seed_limit, min_similarity: config.relationship_seed_min_similarity,
            max_neighbors: config.relationship_max_neighbors_per_seed)
      end

      # @param additional_sql_n [String] Extra WHERE conditions (with 'n.' alias)
      # @param candidate_limit [Integer] Max candidates
      # @return [String] relationship_seeds and relationship_candidates, as one
      #   entry of a WITH list; reads vector_candidates
      #
      def ctes(additional_sql_n:, candidate_limit:)
        [seeds_cte, candidates_cte(additional_sql_n:, candidate_limit:)].join(",\n")
      end

      # @return [String] the relationship_seeds CTE
      def seeds_cte
        <<~SQL.chomp
          relationship_seeds AS (
            SELECT id
            FROM vector_candidates
            WHERE similarity >= #{min_similarity.to_f}
            ORDER BY similarity DESC, id DESC
            LIMIT #{seed_limit.to_i}
          )
        SQL
      end

      # @param additional_sql_n [String] see #ctes
      # @param candidate_limit [Integer] see #ctes
      # @return [String] the relationship_candidates CTE: each node reached, with
      #   the sum of the weights that reach it
      #
      def candidates_cte(additional_sql_n:, candidate_limit:)
        <<~SQL.chomp
          relationship_candidates AS (
            SELECT neighbor.id, sum(neighbor.weight) as relationship_weight
            FROM relationship_seeds seed
            CROSS JOIN LATERAL (
              SELECT n.id, max(edge.weight)::numeric as weight
              FROM (
                SELECT target_id as id, weight FROM node_relationships WHERE source_id = seed.id
                UNION ALL
                SELECT source_id, weight FROM node_relationships WHERE target_id = seed.id
              ) edge
              JOIN nodes n ON n.id = edge.id
              WHERE n.deleted_at IS NULL AND #{HTM::Namespace.sql('n')}
              #{additional_sql_n}
              GROUP BY n.id
              ORDER BY weight DESC, n.id DESC
              LIMIT #{max_neighbors.to_i}
            ) neighbor
            GROUP BY neighbor.id
            ORDER BY relationship_weight DESC, neighbor.id DESC
            LIMIT #{candidate_limit.to_i}
          )
        SQL
      end
    end
  end
end
