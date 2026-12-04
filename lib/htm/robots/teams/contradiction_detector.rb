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
      class ContradictionDetector < Team
        SLUG = 'contradiction_detector'
        NEIGHBORS = 5

        def system_prompt
          <<~TEXT.strip
            You find contradictions in a memory store. A contradiction is two memories
            that cannot both be true now: a changed preference, a corrected fact, an
            updated setting or decision. When you find one, retire the outdated memory
            (usually the older one, unless its content shows it is the correction).
            Memories that are merely different, or both true, are not contradictions.
          TEXT
        end

        def tool_classes = [Tools::SupersedeNode]

        def pending(limit)
          rows = Robots::Neighbors.unreviewed_with_nearest(unreviewed_sql, limit: limit, neighbors: NEIGHBORS)
          rows.group_by { it[:node_id] }.map do |node_id, near|
            { node_id: node_id, others: near.select { in_band?(it) && it[:shared_tags].to_i.positive? }.map { it[:neighbor_id] } }
          end
        end

        def needs_robot?(group) = group[:others].any?

        def brief(group)
          <<~TEXT
            Does memory #{group[:node_id]} contradict any of the others? Dates show which is newer.

            #{node_lines([group[:node_id], *group[:others]])}
          TEXT
        end

        private

        def in_band?(row)
          row[:distance].to_f > @settings.dig(:consolidator, :max_distance).to_f &&
            row[:distance].to_f <= setting(:max_distance).to_f
        end

        def mark_reviewed(group) = mark_nodes_reviewed([group[:node_id]])
      end
    end
  end
end
