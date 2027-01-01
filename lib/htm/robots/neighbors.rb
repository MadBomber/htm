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
      # team can mark it reviewed: it is not looked at again until it changes,
      # so none must mean that there is none, and not that the index of the
      # vectors missed it (see HTM::NearestSql). A proposition is never paired with the
      # node it came from, nor with a sibling proposition of the same source.
      #
      # @param unreviewed [Sequel::SQL::Expression] condition on alias n
      # @param limit [Integer] nodes to return
      # @param neighbors [Integer] neighbors per node
      # @return [Array<Hash>] :node_id, :neighbor_id, :distance, :shared_tags
      #   (how many tags, counting ancestors, the two have in common: nodes
      #   tagged "a:b" and "a:c" share "a"; reserved tags do not count)
      #
      def unreviewed_with_nearest(unreviewed, limit:, neighbors:)
        db = HTM.db
        reserved = HTM::ReservedTags.sql('path_tags')
        paths = ->(node_id) { HTM::Models::Tag.paths_sql(node_id, except: reserved) }
        HTM::Namespace.fetch(<<~SQL, limit.to_i).all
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
          LEFT JOIN LATERAL (#{HTM::Models::NodeLink.nearest_unrelated_sql('todo', limit: neighbors)}) nb ON true
          ORDER BY todo.updated_at DESC, nb.distance
        SQL
      end
    end
  end
end
