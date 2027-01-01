# frozen_string_literal: true

class HTM
  module Robots
    module Teams
      # Lets memory decay: cold memories (not recalled for
      # archivist.cold_after_days, recalled at most archivist.max_access_count
      # times and stated at most archivist.max_restated_count times) that
      # share a tag are replaced by one digest node. A memory said again and
      # again (nodes.restated_count) is not cold, however old it is.
      #
      # Digests, propositions and file chunks are never archived: digests
      # would compound, propositions belong to their source node, and file
      # chunks are re-synced from their file.
      class Archivist < Team
        SLUG = 'archivist'

        SYSTEM_PROMPT = <<~TEXT.strip
          You archive old, rarely used memories. Given memories that share a topic,
          write one digest that keeps every durable fact (names, numbers, dates,
          decisions, preferences) and drops chatter, repetition and anything
          only of momentary interest. Archive only memories the digest fully covers;
          leave out any memory whose facts are still unique and important by not
          listing its id. The digest is recorded as inferred from the memories it
          archives; give your confidence that it is faithful to them. Pass when the
          memories should stay as they are.
        TEXT

        def tool_classes = [Tools::ArchiveNodes]

        def pending(limit)
          cold_groups.first(limit)
        end

        def brief(group)
          <<~TEXT
            These memories are tagged #{group[:tag]} and have not been recalled in #{setting(:cold_after_days)} days,
            and none was stated more than #{setting(:max_restated_count)} time(s).
            Write a digest of them, or pass.

            #{node_lines(group[:node_ids])}
          TEXT
        end

        # Assigns each node to its deepest tag, then lists groups largest first
        #
        # @param rows [Array<Hash>] { node_id:, tag: } one per node/tag link
        # @param max_group [Integer] most nodes per group
        # @return [Array<Hash>] { tag:, node_ids: }
        def self.group_by_deepest_tag(rows, max_group:)
          deepest = rows.group_by { it[:node_id] }.transform_values { deepest_tag(it) }
          deepest.group_by { |_, tag| tag }
                 .map { |tag, pairs| { tag:, node_ids: pairs.map(&:first).sort.first(max_group) } }
                 .sort_by { [-it[:node_ids].size, it[:tag]] }
        end

        # The most specific tag among one node's { node_id:, tag: } rows
        # (most colons; ties go to the later name)
        #
        # @return [String]
        def self.deepest_tag(node_rows) = node_rows.map { it[:tag] }.max_by { [it.count(':'), it] }

        private

        # Only groups of at least archivist.min_group memories are worth a digest
        def robot_case?(group) = group[:node_ids].size >= setting(:min_group).to_i

        def mark_reviewed(group) = mark_nodes_reviewed(group[:node_ids])

        # [{ tag:, node_ids: }] for the most specific tag grouping each cold node;
        # a node with none but reserved tags is in no group
        def cold_groups
          db = HTM.db
          cutoff = Time.now - (setting(:cold_after_days).to_f * 86_400)
          rows = HTM::Namespace.fetch(<<~SQL, cutoff, setting(:max_access_count).to_i, setting(:max_restated_count).to_i).all
            SELECT n.id AS node_id, t.name AS tag
            FROM nodes n
            JOIN node_tags nt ON nt.node_id = n.id AND nt.deleted_at IS NULL
            JOIN tags t ON t.id = nt.tag_id AND t.deleted_at IS NULL AND NOT #{HTM::ReservedTags.sql('t')}
            WHERE n.deleted_at IS NULL
              AND IN_NAMESPACE(n)
              AND n.last_accessed < ?
              AND n.access_count <= ?
              AND n.restated_count <= ?
              AND n.source_id IS NULL
              AND NOT EXISTS (SELECT 1 FROM node_links l WHERE l.kind = 'archived_into' AND l.to_node_id = n.id)
              AND n.epistemic_status <> 'extracted'
              AND #{db.literal(unreviewed_sql)}
          SQL
          self.class.group_by_deepest_tag(rows, max_group: setting(:max_group).to_i)
        end
      end
    end
  end
end
