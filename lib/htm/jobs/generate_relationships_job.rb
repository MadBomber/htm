# frozen_string_literal: true

require_relative 'node_lookup'

class HTM
  module Jobs
    # Edges lighter than this are not stored (see GenerateRelationshipsJob)
    MIN_WEIGHT_THRESHOLD = 0.1
    # Most edges stored per node, highest weight first (see GenerateRelationshipsJob)
    MAX_EDGES_PER_NODE   = 50

    # Background job to compute and upsert weighted edges between nodes.
    #
    # Runs after GenerateTagsJob and after GenerateEntitiesJob, so the
    # node's tags or entities are already present. An edge has two possible
    # sources, each scored as a Jaccard similarity:
    #
    #   tags:     |tags(A) ∩ tags(B)| / |tags(A) ∪ tags(B)|
    #   entities: |entities(A) ∩ entities(B)| / |entities(A) ∪ entities(B)|
    #
    # Entities are counted as the canonical entities standing for them, on
    # active nodes only. node_relationships holds one related_to edge per
    # pair of nodes, so the two scores are combined (see .combine): the
    # edge's weight is the higher score and its origin names the source
    # that gave it, tag_cooccurrence or entity_cooccurrence (tags on a tie).
    #
    # Both directions are stored (A→B and B→A) so the CTE traversal only
    # needs WHERE source_id IN (seeds) with a plain btree index hit.
    #
    # Edges with weight below MIN_WEIGHT_THRESHOLD are skipped.
    # At most MAX_EDGES_PER_NODE edges are created (highest-weight first).
    #
    class GenerateRelationshipsJob
      extend NodeLookup

      # Edge origins, in the order that settles a tie between equal scores
      ORIGINS = %w[tag_cooccurrence entity_cooccurrence].freeze

      # Jaccard similarity of the canonical entities two active nodes
      # mention, for every node sharing an entity with the node bound twice,
      # then the limit
      ENTITY_SQL = <<~SQL
        WITH RECURSIVE roots(id, root_id) AS (
          SELECT id, id FROM entities WHERE merged_into_id IS NULL AND deleted_at IS NULL
          UNION ALL
          SELECT e.id, r.root_id FROM entities e JOIN roots r ON e.merged_into_id = r.id WHERE e.deleted_at IS NULL
        ),
        mine AS (
          SELECT DISTINCT r.root_id
          FROM node_entities ne
          JOIN roots r ON r.id = ne.entity_id
          WHERE ne.node_id = ?
        ),
        shared AS (
          SELECT ne.node_id AS target_id, COUNT(DISTINCT r.root_id) AS shared_count
          FROM node_entities ne
          JOIN roots r ON r.id = ne.entity_id
          JOIN nodes n ON n.id = ne.node_id AND n.deleted_at IS NULL
          WHERE r.root_id IN (SELECT root_id FROM mine)
            AND ne.node_id != ?
          GROUP BY ne.node_id
        ),
        target_counts AS (
          SELECT ne.node_id, COUNT(DISTINCT r.root_id) AS entity_count
          FROM node_entities ne
          JOIN roots r ON r.id = ne.entity_id
          WHERE ne.node_id IN (SELECT target_id FROM shared)
          GROUP BY ne.node_id
        )
        SELECT
          s.target_id,
          s.shared_count::float /
            ((SELECT COUNT(*) FROM mine) + tc.entity_count - s.shared_count)::float AS weight
        FROM shared s
        JOIN target_counts tc ON tc.node_id = s.target_id
        ORDER BY weight DESC, s.target_id
        LIMIT ?
      SQL

      # Compute and persist relationship edges for a node.
      #
      # @param node_id [Integer] ID of the node to process
      #
      def self.perform(node_id:)
        find_node(node_id) or return

        start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        begin
          candidates = compute_candidates(node_id)

          if candidates.empty?
            HTM.logger.info "GenerateRelationshipsJob: No tag- or entity-sharing neighbors for node #{node_id}"
            return
          end

          count = upsert_edges(node_id, candidates)
          elapsed = elapsed_ms(start_time)
          HTM.logger.info "GenerateRelationshipsJob: Upserted #{count} edges for node #{node_id} (#{elapsed}ms)"
        rescue StandardError => e
          HTM.logger.error "GenerateRelationshipsJob: Failed for node #{node_id}: #{e.class.name} - #{e.message}"
        end
      end

      class << self
        # One candidate edge per neighbor from the candidates of each source:
        # the highest score wins and names the edge's origin; on a tie the
        # source listed first in +scored+ does.
        #
        # @param scored [Hash{String => Array<Hash>}] origin => [{target_id:, weight:}]
        # @param limit [Integer] most edges to keep, highest weight first
        # @return [Array<Hash>] {target_id:, weight:, origin:}, by weight descending
        #
        def combine(scored, limit: MAX_EDGES_PER_NODE)
          strongest(scored_edges(scored)).sort_by { [-it[:weight], it[:target_id]] }.first(limit)
        end

        # Every candidate of every source, tagged with its origin
        #
        # @param scored [Hash{String => Array<Hash>}] origin => [{target_id:, weight:}]
        # @return [Array<Hash>] {target_id:, weight: (Float), origin:}, in the order given
        #
        def scored_edges(scored)
          scored.flat_map { |origin, rows| rows.map { { **it.slice(:target_id), weight: it[:weight].to_f, origin: } } }
        end

        # The highest-scoring edge to each neighbor (the earliest of equals)
        #
        # @param edges [Array<Hash>] {target_id:, weight:, origin:}
        # @return [Array<Hash>]
        #
        def strongest(edges)
          edges.group_by { it[:target_id] }.values.map { |found| found.max_by { it[:weight] } }
        end

        private

        # Candidate neighbors [{target_id:, weight:, origin:}] by weight desc,
        # from shared tags and shared entities (see .combine)
        #
        def compute_candidates(node_id)
          combine(ORIGINS.zip([tag_candidates(node_id), entity_candidates(node_id)]).to_h)
        end

        # Nodes sharing a canonical entity with the node [{target_id:, weight:}]
        #
        def entity_candidates(node_id)
          HTM.db.fetch(ENTITY_SQL, node_id, node_id, MAX_EDGES_PER_NODE).all
        end

        # Return candidate neighbor rows [{target_id:, weight:}] sorted by weight desc.
        # Uses a single SQL query to compute Jaccard similarity for all tag-sharing nodes.
        #
        def tag_candidates(node_id)
          HTM.db.fetch(<<~SQL, node_id, node_id, MAX_EDGES_PER_NODE).all
            WITH node_a_tags AS (
              SELECT tag_id
              FROM node_tags
              WHERE node_id = ?
                AND deleted_at IS NULL
            ),
            shared AS (
              SELECT nt.node_id AS target_id, COUNT(*) AS shared_count
              FROM node_tags nt
              WHERE nt.tag_id IN (SELECT tag_id FROM node_a_tags)
                AND nt.node_id != ?
                AND nt.deleted_at IS NULL
              GROUP BY nt.node_id
            ),
            target_tag_counts AS (
              SELECT node_id, COUNT(*) AS tag_count
              FROM node_tags
              WHERE node_id IN (SELECT target_id FROM shared)
                AND deleted_at IS NULL
              GROUP BY node_id
            ),
            source_tag_count AS (
              SELECT COUNT(*) AS tag_count FROM node_a_tags
            )
            SELECT
              s.target_id,
              s.shared_count::float /
                (sc.tag_count + tc.tag_count - s.shared_count)::float AS weight
            FROM shared s
            JOIN target_tag_counts tc ON tc.node_id = s.target_id
            CROSS JOIN source_tag_count sc
            WHERE sc.tag_count > 0
              AND (sc.tag_count + tc.tag_count - s.shared_count) > 0
            ORDER BY weight DESC
            LIMIT ?
          SQL
        end

        # Upsert both directions for each candidate above the weight threshold.
        # Uses INSERT ... ON CONFLICT DO UPDATE so re-runs refresh stale weights.
        #
        # @return [Integer] number of edge-pairs inserted or updated
        #
        def upsert_edges(node_id, candidates)
          now  = Time.now
          rows = candidates.flat_map { edge_pair(node_id, it, now) }
          return 0 if rows.empty?

          excluded = Sequel[:excluded]
          HTM.db[:node_relationships].insert_conflict(
            target:  %i[source_id target_id rel_type],
            update:  { weight: excluded[:weight], origin: excluded[:origin], updated_at: excluded[:updated_at] }
          ).multi_insert(rows)

          rows.length / 2
        end

        # Rows for both directions of one candidate edge
        #
        # @param node_id [Integer] the node being processed
        # @param candidate [Hash] {target_id:, weight:, origin:}
        # @param now [Time] timestamp for created_at/updated_at
        # @return [Array<Hash>] two rows, or none when the weight is below MIN_WEIGHT_THRESHOLD
        #
        def edge_pair(node_id, candidate, now)
          weight = candidate[:weight].to_f
          return [] if weight < MIN_WEIGHT_THRESHOLD

          target_id = candidate[:target_id]
          edge = { rel_type: 'related_to', origin: candidate[:origin], weight:, created_at: now, updated_at: now }
          [{ source_id: node_id, target_id:, **edge }, { source_id: target_id, target_id: node_id, **edge }]
        end

        def elapsed_ms(start_time)
          ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round
        end
      end
    end
  end
end
