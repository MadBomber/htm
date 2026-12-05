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
      #
      def unreviewed_with_nearest(unreviewed, limit:, neighbors:)
        db = HTM.db
        db.fetch(<<~SQL, limit.to_i, neighbors.to_i).all
          WITH todo AS (
            SELECT n.id, n.embedding, n.metadata, n.updated_at
            FROM nodes n
            WHERE n.deleted_at IS NULL
              AND n.embedding IS NOT NULL
              AND #{db.literal(unreviewed)}
            ORDER BY n.updated_at DESC
            LIMIT ?
          )
          SELECT todo.id AS node_id, nb.id AS neighbor_id, nb.distance,
                 (SELECT count(*) FROM node_tags a
                    JOIN node_tags b ON b.tag_id = a.tag_id AND b.node_id = nb.id AND b.deleted_at IS NULL
                   WHERE a.node_id = todo.id AND a.deleted_at IS NULL) AS shared_tags
          FROM todo
          LEFT JOIN LATERAL (
            SELECT m.id, (todo.embedding <=> m.embedding) AS distance
            FROM nodes m
            WHERE m.deleted_at IS NULL
              AND m.embedding IS NOT NULL
              AND m.id <> todo.id
              AND NOT EXISTS (
                SELECT 1 FROM node_links d
                WHERE d.kind = 'derived_from'
                  AND ((d.from_node_id = m.id AND d.to_node_id = todo.id)
                       OR (d.from_node_id = todo.id AND d.to_node_id = m.id))
              )
              AND NOT EXISTS (
                SELECT 1 FROM node_links dt
                JOIN node_links dm ON dm.kind = 'derived_from' AND dm.to_node_id = dt.to_node_id
                WHERE dt.kind = 'derived_from' AND dt.from_node_id = todo.id AND dm.from_node_id = m.id
              )
            ORDER BY todo.embedding <=> m.embedding
            LIMIT ?
          ) nb ON true
          ORDER BY todo.updated_at DESC, nb.distance
        SQL
      end
    end
  end
end
