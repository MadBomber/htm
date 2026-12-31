# frozen_string_literal: true

class HTM
  module Robots
    # Nearest-neighbor lookups the consolidator and contradiction teams share
    module Neighbors
      module_function

      # Up to +limit+ unreviewed nodes with embeddings, each with its
      # +neighbors+ nearest active nodes by cosine distance
      #
      # A node with no neighbor still appears once (neighbor_id nil), so the
      # team can mark it reviewed. A proposition is never paired with the
      # node it came from, nor with a sibling proposition of the same source.
      #
      # @param unreviewed [Sequel::SQL::Expression] condition on alias n
      # @param limit [Integer] nodes to return
      # @param neighbors [Integer] neighbors per node
      # @return [Array<Hash>] :node_id, :neighbor_id, :distance, :shared_tags
      #   (how many tags, counting ancestors, the two have in common: nodes
      #   tagged "a:b" and "a:c" share "a")
      #
      def unreviewed_with_nearest(unreviewed, limit:, neighbors:)
        db = HTM.db
        paths = HTM::Models::Tag.method(:paths_sql)
        HTM::Namespace.fetch(<<~SQL, limit.to_i, neighbors.to_i).all
          WITH todo AS (
            SELECT n.id, n.embedding, n.metadata, n.updated_at
            FROM nodes n
            WHERE n.deleted_at IS NULL
              AND IN_NAMESPACE(n)
              AND n.embedding IS NOT NULL
              AND #{db.literal(unreviewed)}
            ORDER BY n.updated_at DESC
            LIMIT ?
          )
          SELECT todo.id AS node_id, nb.id AS neighbor_id, nb.distance,
                 (SELECT count(*) FROM (
                    #{paths.call('todo.id')}
                    INTERSECT
                    #{paths.call('nb.id')}
                  ) shared_paths) AS shared_tags
          FROM todo
          LEFT JOIN LATERAL (
            SELECT m.id, (todo.embedding <=> m.embedding) AS distance
            FROM nodes m
            WHERE m.deleted_at IS NULL
              AND IN_NAMESPACE(m)
              AND m.embedding IS NOT NULL
              AND m.id <> todo.id
              AND #{HTM::Models::NodeLink.unrelated_by_derivation_sql('todo.id', 'm.id')}
            ORDER BY todo.embedding <=> m.embedding
            LIMIT ?
          ) nb ON true
          ORDER BY todo.updated_at DESC, nb.distance
        SQL
      end
    end
  end
end
