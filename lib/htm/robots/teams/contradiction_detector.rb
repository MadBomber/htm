# frozen_string_literal: true

class HTM
  module Robots
    module Teams
      # Retires memories that newer memories contradict.
      #
      # Contradictions are about the same subject but not the same statement,
      # so the candidates are each unreviewed node's neighbors in the band
      # between consolidator.max_distance (closer is a duplicate) and
      # contradiction_detector.max_distance, that share at least one tag.
      # When both memories mention entities they must also share one
      # (HTM::EntityAgreement): memories about different people or things do not
      # contradict each other.
      class ContradictionDetector < Team
        SLUG = 'contradiction_detector'
        NEIGHBORS = 5

        SYSTEM_PROMPT = <<~TEXT.strip
          You find contradictions in a memory store. A contradiction is two memories
          that cannot both be true now: a changed preference, a corrected fact, an
          updated setting or decision. When you find one, retire the outdated memory
          (usually the one that occurred earlier, unless its content shows it is the
          correction). Judge age by when a memory occurred, not when it was recorded.
          Each memory says how it is known: stated (asserted) and extracted memories
          are direct evidence; inferred memories and hypotheses are not. Prefer a
          stated memory over an inferred one regardless of age: an inferred memory
          or hypothesis never retires a stated one. When two directly known
          memories conflict and neither is clearly newer, or the newer one is only
          inferred, record the conflict and keep both.
          Memories that are merely different, or both true, are not contradictions.
          Say what kind of change it was: removed (something stopped being true),
          restored (something true before is true again) or changed (a value was
          replaced).
        TEXT

        def tool_classes = [Tools::SupersedeNode, Tools::RecordConflict]

        def pending(limit)
          rows = Robots::Neighbors.unreviewed_with_nearest(unreviewed_sql, limit: limit, neighbors: NEIGHBORS)
          same_subject(rows.group_by { it[:node_id] }.transform_values { |near| near.select { candidate?(it) }.map { it[:neighbor_id] } })
        end

        def brief(group)
          node_id, others = group.values_at(:node_id, :others)
          <<~TEXT
            Does memory #{node_id} contradict any of the others? Occurred dates show which is newer.

            #{node_lines([node_id, *others])}
          TEXT
        end

        private

        # Only a node with a neighbor in the band can be contradicted
        def robot_case?(group) = group[:others].any?

        # A neighbor in the band that shares a tag with the node
        def candidate?(row) = in_band?(row) && row[:shared_tags].to_i.positive?

        # One case per node, without the neighbors whose entities show they are
        # about something else (both mention entities, none in common)
        #
        # @param neighbors [Hash{Integer => Array<Integer>}] candidate neighbor ids by node id
        # @return [Array<Hash>] :node_id and :others
        def same_subject(neighbors)
          paired   = neighbors.reject { |_node_id, others| others.empty? }
          entities = paired.empty? ? {} : HTM::EntityAgreement.entities_by_node(paired.flatten(2))
          neighbors.map { |node_id, others| { node_id:, others: HTM::EntityAgreement.related_ids(node_id, others, entities) } }
        end

        # Farther than a duplicate, close enough to be about the same subject
        def in_band?(row)
          distance = row[:distance].to_f
          distance > setting(:max_distance, team: :consolidator).to_f && distance <= setting(:max_distance).to_f
        end

        def mark_reviewed(group) = mark_nodes_reviewed([group[:node_id]])
      end
    end
  end
end
